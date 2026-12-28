import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/headphones/autoeq_directory.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/donate_page.dart';
import 'package:mornye/screens/settings/log_screen.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/mornye_touch_ink.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart' show RowChevron;
import 'package:mornye/widgets/settings_page_frame.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // The picture over the part is the mark and the version, and the two
    // pages that have no place of their own start here.
    final part = SettingsPartScope.maybeOf(context) != null;

    return PopScope(
      canPop: true,
      child: SettingsPageFrame(
        title: context.l10n.aboutTitle,
        slivers: [
          if (part)
            SliverToBoxAdapter(
              child: SettingsGroup(
                connected: true,
                children: [
                  SettingsItem(
                    icon: Icons.favorite_border,
                    title: context.l10n.settingsDonate,
                    subtitle: context.l10n.settingsDonateSubtitle,
                    onTap: () =>
                        pushPage<void>(context, (_) => const DonatePage()),
                  ),
                  SettingsItem(
                    icon: Icons.article_outlined,
                    title: context.l10n.logTitle,
                    subtitle: context.l10n.settingsLogsSubtitle,
                    onTap: () =>
                        pushPage<void>(context, (_) => const LogScreen()),
                  ),
                ],
              ),
            )
          else
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16 + wideListInset(context),
                  16,
                  16 + wideListInset(context),
                  8,
                ),
                child: _AppHeaderCard(),
              ),
            ),

          ...settingsSectionSlivers(
            title: context.l10n.aboutContributors,
            connected: true,
            children: [
              _ContributorItem(
                name: AppInfo.mobileAuthor,
                description: context.l10n.aboutMobileDeveloper,
                githubUsername: AppInfo.mobileAuthor,
                showDivider: true,
              ),
              _ContributorItem(
                name: 'Amonoman',
                description: context.l10n.aboutAppManager,
                githubUsername: 'Amonoman',
                showDivider: true,
              ),
              _ContributorItem(
                name: 'Ruubiiiii',
                description: context.l10n.aboutBackendContributor,
                githubUsername: 'Ruubiiiii',
                showDivider: false,
              ),
            ],
          ),

          SliverToBoxAdapter(
            child: SettingsSectionHeader(title: context.l10n.aboutTranslators),
          ),
          const SliverToBoxAdapter(child: _TranslatorsSection()),

          ...settingsSectionSlivers(
            title: context.l10n.aboutSpecialThanks,
            connected: true,
            children: [
              _ContributorItem(
                name: 'binimum',
                description: context.l10n.aboutBinimumDesc,
                githubUsername: 'binimum',
                showDivider: true,
              ),
              _ContributorItem(
                name: 'sachinsenal0x64',
                description: context.l10n.aboutSachinsenalDesc,
                githubUsername: 'sachinsenal0x64',
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.swap_horiz_rounded,
                title: 'UniTune',
                subtitle: context.l10n.aboutUnituneDesc,
                onTap: () => _launchUrl(
                  context,
                  'https://github.com/FlazeIGuess/unitune-api',
                ),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.library_music_outlined,
                title: 'MusicBrainz',
                subtitle: context.l10n.aboutMusicBrainzDesc,
                onTap: () => _launchUrl(context, 'https://musicbrainz.org'),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.radio_outlined,
                title: 'Radio Browser',
                subtitle: context.l10n.aboutRadioBrowserDesc,
                onTap: () =>
                    _launchUrl(context, 'https://www.radio-browser.info/'),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.hub_outlined,
                title: 'Squigly',
                subtitle: context.l10n.aboutSquiglyDesc,
                onTap: () => _launchUrl(context, 'https://squigly.link'),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.headphones_outlined,
                title: 'AutoEq',
                subtitle: context.l10n.aboutAutoEqDesc,
                onTap: () => _launchUrl(context, AutoEqDirectory.siteUrl),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.lyrics_outlined,
                title: 'Zarz-LRC',
                subtitle: context.l10n.lyricsProviderZarzLrcDesc,
                onTap: () => _launchUrl(
                  context,
                  'https://api.zarz.moe/apple-music/docs',
                ),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.lyrics_outlined,
                title: 'Paxsenix',
                subtitle: context.l10n.lyricsProviderPaxsenixDesc,
                onTap: () => _launchUrl(context, 'https://lyrics.paxsenix.org'),
                showDivider: false,
              ),
            ],
          ),

          ...settingsSectionSlivers(
            title: context.l10n.aboutLinks,
            connected: true,
            children: [
              _AboutSettingsItem(
                icon: Icons.phone_android,
                title: context.l10n.aboutMobileSource,
                subtitle: 'github.com/${AppInfo.githubRepo}',
                onTap: () => _launchUrl(context, AppInfo.githubUrl),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.lyrics_outlined,
                title: context.l10n.aboutLyricsWebsite,
                subtitle: 'lyrics.zarz.moe',
                onTap: () => _launchUrl(context, 'https://lyrics.zarz.moe'),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.monitor_heart_outlined,
                title: context.l10n.aboutServiceStatus,
                subtitle: 'status.zarz.moe',
                onTap: () => _launchUrl(context, 'https://status.zarz.moe'),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.bug_report_outlined,
                title: context.l10n.aboutReportIssue,
                subtitle: context.l10n.aboutReportIssueSubtitle,
                onTap: () =>
                    _launchUrl(context, '${AppInfo.githubUrl}/issues/new'),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.lightbulb_outline,
                title: context.l10n.aboutFeatureRequest,
                subtitle: context.l10n.aboutFeatureRequestSubtitle,
                onTap: () => _launchUrl(
                  context,
                  '${AppInfo.githubUrl}/issues/new'
                  '?template=feature_request.yml',
                ),
                showDivider: false,
              ),
            ],
          ),

          ...settingsSectionSlivers(
            title: context.l10n.aboutSocial,
            connected: true,
            children: [
              _AboutSettingsItem(
                icon: Icons.telegram,
                title: context.l10n.aboutTelegramChannel,
                subtitle: context.l10n.aboutTelegramChannelSubtitle,
                onTap: () => _launchUrl(context, 'https://t.me/mornyeupdates'),
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.forum_outlined,
                title: context.l10n.aboutTelegramChat,
                subtitle: context.l10n.aboutTelegramChatSubtitle,
                onTap: () =>
                    _launchUrl(context, 'https://t.me/mornyecommunity'),
                showDivider: false,
              ),
            ],
          ),

          ...settingsSectionSlivers(
            title: context.l10n.aboutApp,
            connected: true,
            children: [
              _AboutSettingsItem(
                icon: Icons.info_outline,
                title: context.l10n.aboutVersion,
                subtitle:
                    'v${AppInfo.displayVersion} (build ${AppInfo.buildNumber})',
                showDivider: true,
              ),
              _AboutSettingsItem(
                icon: Icons.policy_outlined,
                title: MaterialLocalizations.of(context).licensesPageTitle,
                subtitle: AppInfo.license,
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: AppInfo.appName,
                  applicationVersion: AppInfo.displayVersion,
                  applicationLegalese: AppInfo.copyright,
                ),
                showDivider: false,
              ),
            ],
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  AppInfo.shortGitCommit.isEmpty
                      ? AppInfo.copyright
                      : '${AppInfo.copyright} · ${AppInfo.shortGitCommit}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),

          const SliverToBoxAdapter(child: SizedBox(height: 16)),
        ],
      ),
    );
  }
}

/// Opens [url]; a link nothing can open says so instead of doing nothing.
Future<void> _launchUrl(BuildContext context, String url) async {
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView);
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

class _AppHeaderCard extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = constraints.maxWidth;
        final shortestSide = MediaQuery.sizeOf(context).shortestSide;
        final textScale = MediaQuery.textScalerOf(
          context,
        ).scale(1.0).clamp(1.0, 1.4);
        // Mornye shows the mark and name on the page, without a card.
        final plain = context.isMornye;
        final logoSize = plain ? 64.0 : (shortestSide * 0.22).clamp(72.0, 88.0);
        final contentPadding = plain
            ? 8.0
            : (cardWidth * 0.06).clamp(16.0, 24.0);
        final titleGap = plain
            ? 10.0
            : (16 * (1 + ((textScale - 1) * 0.2))).clamp(12.0, 20.0);

        return Container(
          decoration: BoxDecoration(
            // Material sits on the settings group tier beside the groups below.
            color: plain ? null : settingsGroupColor(context),
            borderRadius: BorderRadius.circular(20),
          ),
          padding: EdgeInsets.all(contentPadding),
          child: Column(
            children: [
              Container(
                width: logoSize,
                height: logoSize,
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  shape: BoxShape.circle,
                ),
                // The asset is the bare mark, so inset it within the disc.
                padding: EdgeInsets.all(logoSize * 0.24),
                child: Image.asset(
                  'assets/images/logo-transparent.png',
                  cacheWidth:
                      (logoSize * MediaQuery.devicePixelRatioOf(context))
                          .ceil()
                          .clamp(64, 512),
                  // The mark on the app's icon is white in light and dark.
                  color: context.isMornye
                      ? Colors.white
                      : colorScheme.onPrimary,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.asset(
                      'assets/images/logo.png',
                      width: logoSize,
                      height: logoSize,
                      cacheWidth:
                          (logoSize * MediaQuery.devicePixelRatioOf(context))
                              .ceil()
                              .clamp(64, 512),
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ),
              SizedBox(height: titleGap),
              Text(
                AppInfo.appName,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                padding: plain
                    ? EdgeInsets.zero
                    : const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: plain
                    ? null
                    : BoxDecoration(
                        color: colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                child: Text(
                  'v${AppInfo.displayVersion}',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: plain
                        ? colorScheme.onSurfaceVariant
                        : colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              SizedBox(height: titleGap),
              Text(
                context.l10n.aboutAppDescription,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ContributorItem extends StatelessWidget {
  final String name;
  final String description;
  final String githubUsername;
  final bool showDivider;

  const _ContributorItem({
    required this.name,
    required this.description,
    required this.githubUsername,
    this.showDivider = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    void open() => _launchUrl(context, 'https://github.com/$githubUsername');
    Widget avatar(double size) {
      final fallback = Container(
        width: size,
        height: size,
        color: colorScheme.surfaceContainerHighest,
        child: AppIcon(
          Icons.person,
          color: colorScheme.onSurfaceVariant,
          size: size / 2,
        ),
      );
      return ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.3),
        child: CachedNetworkImage(
          imageUrl: 'https://github.com/$githubUsername.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          memCacheWidth: 120,
          memCacheHeight: 120,
          cacheManager: CoverCacheManager.instance,
          placeholder: (context, url) => fallback,
          errorWidget: (context, url, error) => fallback,
        ),
      );
    }

    if (MornyeSettingsForm.of(context)) {
      return SettingsFormLinkRow(
        leading: avatar(24),
        title: name,
        subtitle: description,
        onTap: open,
      );
    }

    // A computer's row: a small portrait on the column's edge.
    final desktop = MornyeSettingsTheme.desktopList(context);
    final edge = desktop ? context.tokens.rowPaddingH : 20.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConnectedRowPress(
          enabled: true,
          child: InkWell(
            onTap: open,
            splashColor: rowSplash(
              context,
              colorScheme.primary.withValues(alpha: 0.12),
            ),
            highlightColor: rowHighlight(
              context,
              colorScheme.primary.withValues(alpha: 0.08),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: edge,
                vertical: desktop ? 6 : 12,
              ),
              child: Row(
                children: [
                  avatar(desktop ? 28 : 40),
                  SizedBox(width: desktop ? 10 : 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          description,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  context.isMornye && !isDesktopPlatform
                      ? const RowChevron()
                      : AppIcon(
                          Icons.chevron_right,
                          size: desktop ? context.tokens.rowChevronSize : null,
                          color: colorScheme.onSurfaceVariant,
                        ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider && !settingsRowHidesDivider(context))
          Divider(
            height: 1,
            thickness: 1,
            indent: desktop ? edge : 76,
            endIndent: edge,
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
      ],
    );
  }
}

class _Translator {
  final String name;
  final String crowdinUsername;
  final String flag;

  const _Translator({
    required this.name,
    required this.crowdinUsername,
    required this.flag,
  });
}

class _TranslatorsSection extends StatelessWidget {
  const _TranslatorsSection();

  static const List<_Translator> _translators = [
    _Translator(
      name: 'Pedro Marcondes',
      crowdinUsername: 'justapedro',
      flag: '🇵🇹',
    ),
    _Translator(
      name: 'Credits 125',
      crowdinUsername: 'credits125',
      flag: '🇪🇸',
    ),
    _Translator(
      name: 'Владислав',
      crowdinUsername: 'odinokiy_kot',
      flag: '🇷🇺',
    ),
    _Translator(name: 'Amonoman', crowdinUsername: 'amonoman', flag: '🇩🇪'),
    _Translator(
      name: 'Re*Index.(ot_inc)',
      crowdinUsername: 'ot_inc',
      flag: '🇯🇵',
    ),
    _Translator(name: 'unkn0wn', crowdinUsername: 'rdclvi', flag: '🇮🇩'),
    _Translator(
      name: 'lunching1272',
      crowdinUsername: 'lunching1272',
      flag: '🇨🇳',
    ),
    _Translator(
      name: 'Serhii Ilchenko',
      crowdinUsername: 'Sega_Mostky',
      flag: '🇺🇦',
    ),
    _Translator(
      name: 'Serhii Ilchenko',
      crowdinUsername: 'Sega_Mostky',
      flag: '🇷🇺',
    ),
    _Translator(name: 'Girl-lass', crowdinUsername: 'Girl-lass', flag: '🇨🇳'),
    _Translator(name: 'Kaan', crowdinUsername: 'glai', flag: '🇹🇷'),
    _Translator(
      name: 'BedirhanGltkn',
      crowdinUsername: 'bedirhangltkn',
      flag: '🇹🇷',
    ),
    _Translator(name: 'Mickael81', crowdinUsername: 'Mickael81', flag: '🇫🇷'),
    _Translator(name: 'BrandQc', crowdinUsername: 'BrandQc', flag: '🇫🇷'),
    _Translator(
      name: 'blackgold8282',
      crowdinUsername: 'blackgold8282',
      flag: '🇰🇷',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // The desktop form lists the names in two columns of plain text on its
    // control column, without a card or chips.
    if (MornyeSettingsForm.of(context)) {
      return SettingsFormGroup(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const gap = 12.0;
                final width = (constraints.maxWidth - gap) / 2;
                return Wrap(
                  spacing: gap,
                  children: [
                    for (final translator in _translators)
                      SizedBox(
                        width: width,
                        child: _FormTranslatorName(translator: translator),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    }

    if (MornyeSettingsTheme.desktopList(context)) {
      // A computer lists the names as plain text in three columns.
      final edge =
          MornyeSettingsTheme.desktopColumnEdge + context.tokens.rowPaddingH;
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: edge),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final width = (constraints.maxWidth - gap * 2) / 3;
            return Wrap(
              spacing: gap,
              children: [
                for (final translator in _translators)
                  SizedBox(
                    width: width,
                    child: _FormTranslatorName(translator: translator),
                  ),
              ],
            );
          },
        ),
      );
    }
    // A Mornye phone lists the names in two columns of one white group.
    if (context.isMornye) {
      return SettingsGroup(
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.tokens.rowPaddingH,
              vertical: context.tokens.gapSm,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const gap = 12.0;
                final width = (constraints.maxWidth - gap) / 2;
                return Wrap(
                  spacing: gap,
                  children: [
                    for (final translator in _translators)
                      SizedBox(
                        width: width,
                        height: 44,
                        child: _FormTranslatorName(translator: translator),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: settingsGroupColor(context),
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _translators
              .map((translator) => _TranslatorChip(translator: translator))
              .toList(),
        ),
      ),
    );
  }
}

class _TranslatorChip extends StatelessWidget {
  final _Translator translator;

  const _TranslatorChip({required this.translator});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      color: colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: () => _launchUrl(
          context,
          'https://crowdin.com/profile/${translator.crowdinUsername}',
        ),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 10,
                backgroundColor: colorScheme.primary.withValues(alpha: 0.2),
                child: Text(
                  translator.name.isNotEmpty
                      ? translator.name[0].toUpperCase()
                      : '?',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                translator.name,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colorScheme.onSecondaryContainer,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Text(translator.flag, style: const TextStyle(fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A translator in the desktop form: the name in 13pt with the flag after
/// it, lit under the pointer; a click opens the translator's profile.
class _FormTranslatorName extends StatelessWidget {
  const _FormTranslatorName({required this.translator});

  final _Translator translator;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () => _launchUrl(
          context,
          'https://crowdin.com/profile/${translator.crowdinUsername}',
        ),
        borderRadius: BorderRadius.circular(6),
        hoverColor: colors.onSurface.withValues(alpha: 0.05),
        highlightColor: colors.onSurface.withValues(alpha: 0.08),
        splashFactory: NoSplash.splashFactory,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Flexible(
                child: Text(
                  translator.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              const SizedBox(width: 5),
              Text(translator.flag, style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

class _AboutSettingsItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool showDivider;

  const _AboutSettingsItem({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.showDivider = true,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    if (MornyeSettingsForm.of(context)) {
      return SettingsSearchTarget(
        label: title,
        child: SettingsFormLinkRow(
          leading: AppIcon(
            context.adaptiveIcon(icon),
            color: colorScheme.primary,
            size: 18,
          ),
          title: title,
          subtitle: subtitle,
          onTap: onTap,
        ),
      );
    }

    final desktop = MornyeSettingsTheme.desktopList(context);
    final edge = desktop ? context.tokens.rowPaddingH : 20.0;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConnectedRowPress(
          enabled: onTap != null,
          child: InkWell(
            onTap: onTap,
            splashColor: rowSplash(
              context,
              colorScheme.primary.withValues(alpha: 0.12),
            ),
            highlightColor: rowHighlight(
              context,
              colorScheme.primary.withValues(alpha: 0.08),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: edge,
                vertical: desktop ? context.tokens.rowPaddingV : 12,
              ),
              child: Row(
                children: [
                  if (!desktop) ...[
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: AppIcon(
                        context.adaptiveIcon(icon),
                        color: context.isMornye
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (onTap != null)
                    context.isMornye && !isDesktopPlatform
                        ? const RowChevron()
                        : AppIcon(
                            Icons.chevron_right,
                            size: desktop
                                ? context.tokens.rowChevronSize
                                : null,
                            color: colorScheme.onSurfaceVariant,
                          ),
                ],
              ),
            ),
          ),
        ),
        if (showDivider && !settingsRowHidesDivider(context))
          Divider(
            height: 1,
            thickness: 1,
            // 20 + 40 + 16 = 76 (same as contributor item)
            indent: desktop ? edge : 76,
            endIndent: edge,
            color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          ),
      ],
    );
    return SettingsSearchTarget(label: title, child: content);
  }
}
