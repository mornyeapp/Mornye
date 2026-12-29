part of 'shelf_extension_page.dart';

/// The icon, the name, and how the extension is.
class _Name extends ConsumerWidget {
  const _Name({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  String _line(BuildContext context, {required bool asking}) {
    final l10n = context.l10n;
    if (item.busy) return l10n.shelfGetting(item.newest);
    if (item.broken) return l10n.shelfNotStarting;
    if (item.silent) {
      return asking ? l10n.shelfAsking : l10n.shelfServiceSilent;
    }
    if (item.hasUpdate) {
      return l10n.shelfVersionAndReady(item.version, item.newest);
    }
    final date = item.version == item.newest ? item.offer?.updatedAt ?? '' : '';
    return [
      l10n.extensionsVersion(item.version),
      if (date.isNotEmpty) extensionDateLabel(context, date),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final phone = materialPhoneLayout(context);
    final asking = ref.watch(
      shelfAskingProvider.select((asked) => asked.contains(item.id)),
    );
    final icon = ShelfIconBox(item.id, size: _FlyingIcon.sizeOf(context));
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(
        children: [
          AnimatedBuilder(
            key: page._iconSlot,
            animation: page._opening,
            builder: (context, child) => Opacity(
              // On its way it is drawn over the page.
              opacity:
                  page._opening.isCompleted ||
                      page.widget.route?.iconRect == null
                  ? 1
                  : 0,
              child: child,
            ),
            child: icon,
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: phone ? 28 : 32,
                      height: 1.12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.6,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                ShelfLine(
                  _line(context, asking: asking),
                  maxLines: 2,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: item.troubled && !item.busy
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What there is to do: install it, or update it, switch it and remove it.
class _Actions extends ConsumerWidget {
  const _Actions({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final offer = page._offerOf(item);
    final asking = ref.watch(
      shelfAskingProvider.select((asked) => asked.contains(item.id)),
    );
    final double Function(ShelfPicture)? fill = item.busy
        ? (picture) => picture.fillOf(item.key)
        : null;
    final motion = AppMotion.surface(context);
    final missing = offer?.sourceMissing ?? false;
    final needsApp = offer?.requiresNewerApp ?? false;
    final top = !item.installed
        ? ShelfButton(
            key: const ValueKey('install'),
            large: true,
            label: item.busy ? l10n.shelfInstalling : l10n.storeInstall,
            fill: fill,
            onPressed: item.busy || needsApp || offer == null
                ? null
                : () => page._install(offer),
          )
        : item.busy
        ? ShelfButton(
            key: const ValueKey('update'),
            large: true,
            label: l10n.shelfUpdating,
            fill: fill,
            onPressed: null,
          )
        : item.silent
        ? ShelfButton(
            key: const ValueKey('check'),
            large: true,
            label: asking ? l10n.shelfAsking : l10n.shelfCheckAgain,
            onPressed: asking
                ? null
                : () => ref.read(shelfAskingProvider.notifier).ask(item.id),
          )
        : item.hasUpdate
        ? ShelfButton(
            key: const ValueKey('update'),
            large: true,
            label: l10n.shelfUpdateTo(item.newest),
            onPressed: () => page._update(offer!),
          )
        : item.broken
        ? ShelfButton(
            key: const ValueKey('retry'),
            large: true,
            label: l10n.dialogRetry,
            onPressed: page._retrying ? null : () => page._retry(item),
          )
        : null;
    final notices = [
      if (missing)
        ErrorCard(
          key: const ValueKey('store-source-missing'),
          inline: true,
          icon: Icons.link_off,
          error: offer!.sources.isNotEmpty
              ? l10n.storeSourceMissing
              : l10n.storeSourceMissingNoOther,
          colorScheme: scheme,
        ),
      if (needsApp)
        ErrorCard(
          key: const ValueKey('store-requires-newer-app'),
          inline: true,
          icon: Icons.system_update,
          error: l10n.storeRequiresNewerApp(offer!.minAppVersion ?? ''),
          colorScheme: scheme,
        ),
      if (item.copy case final copy? when item.broken)
        ErrorCard(
          inline: true,
          error: context.friendlyError(
            copy.errorMessage,
            fallback: l10n.extensionsErrorLoading,
          ),
          colorScheme: scheme,
        ),
    ];
    final buttons = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ?top,
        if (item.installed && item.copy != null)
          _Switch(page: page, item: item),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final notice in notices)
            Padding(padding: const EdgeInsets.only(bottom: 16), child: notice),
          // It cannot take a duration of zero.
          if (motion.duration == Duration.zero)
            buttons
          else
            AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: Alignment.topCenter,
              clipBehavior: Clip.none,
              child: buttons,
            ),
        ],
      ),
    );
  }
}

/// Whether the extension is on, and the bin beside it.
class _Switch extends StatelessWidget {
  const _Switch({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final on = item.enabled;
    final height = math.max(
      isDesktopPlatform ? 50.0 : 58.0,
      MediaQuery.textScalerOf(context).scale(17) * 1.4 + 20,
    );
    final toggle = item.broken ? null : () => page._switch(item, !on);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 260), Curves.easeOutCubic),
    );
    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: MergeSemantics(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: on ? 1 : 0),
              duration: motion.duration,
              curve: motion.curve,
              builder: (context, lit, child) => ExpressivePressable(
                color: Color.lerp(
                  settingsGroupColor(context),
                  scheme.secondaryContainer,
                  lit,
                ),
                shape: const StadiumBorder(),
                pressedShape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(18)),
                ),
                onTap: toggle,
                child: child!,
              ),
              child: SizedBox(
                height: height,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 26, end: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: ExcludeSemantics(
                          child: ShelfLine(
                            on ? l10n.audioInfoOn : l10n.audioInfoOff,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: on
                                  ? scheme.onSecondaryContainer
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                      AppSwitch(
                        value: on,
                        semanticLabel: item.name,
                        onChanged: toggle == null ? null : (_) => toggle(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox.square(
          dimension: height,
          child: AppIconButton.filledTonal(
            key: const ValueKey('remove'),
            icon: const Icon(Icons.delete_outline),
            tooltip: l10n.dialogRemove,
            style: IconButton.styleFrom(
              backgroundColor: settingsGroupColor(context),
              foregroundColor: scheme.onSurface,
              fixedSize: Size.square(height),
            ),
            onPressed: item.busy ? null : () => unawaited(page._remove(item)),
          ),
        ),
      ],
    );
  }
}

class _About extends StatelessWidget {
  const _About({required this.item});

  final ShelfItem item;

  @override
  Widget build(BuildContext context) {
    final text = item.description;
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: ExtensionDescription(
        text: text,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          fontSize: 17,
          height: 1.45,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

/// A heading with what belongs under it.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [ShelfHeading(title), child],
    ),
  );
}

/// Takes the height of [child] on the surface spring when it changes.
class _Growing extends StatelessWidget {
  const _Growing({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.surface(context);
    // It cannot take a duration of zero.
    if (motion.duration == Duration.zero) return child;
    return AnimatedSize(
      duration: motion.duration,
      curve: motion.curve,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

/// One line of a group: a picture, words, and what ends it.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.color,
    this.onTap,
    this.selected,
    this.tall = false,
    this.lines = 2,
  });

  final Widget leading;
  final String title;
  final String? subtitle;

  /// The most lines [subtitle] takes.
  final int lines;
  final Widget? trailing;

  /// The colour of the words when they say that something is wrong.
  final Color? color;
  final VoidCallback? onTap;
  final bool? selected;
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mouse = isDesktopPlatform;
    final least = tall ? (mouse ? 62.0 : 68.0) : (mouse ? 52.0 : 58.0);
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: least),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 14, 8),
        child: Row(
          children: [
            SizedBox(width: 26, child: Center(child: leading)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShelfLine(
                    title,
                    maxLines: 3,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: mouse ? 15 : 16,
                      height: 1.3,
                      fontWeight: tall ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: 0,
                      color: color ?? scheme.onSurface,
                    ),
                  ),
                  if (subtitle case final subtitle?)
                    ShelfLine(
                      subtitle,
                      maxLines: lines,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: mouse ? 13 : 14,
                        height: 1.35,
                        color: color ?? scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (trailing case final trailing?) ...[
              const SizedBox(width: 10),
              ShelfSnug(child: trailing),
            ],
          ],
        ),
      ),
    );
    final onTap = this.onTap;
    if (onTap == null) return MergeSemantics(child: row);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// What the extension can do. Every line shows itself in the picture.
class _Brings extends ConsumerWidget {
  const _Brings({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final abilities = item.abilities;
    if (abilities.isEmpty) return const SizedBox.shrink();
    final motion = ref.watch(shelfMotionProvider);
    final scheme = Theme.of(context).colorScheme;
    final downloads = ExtensionAbility.downloads(item.offer, item.copy);
    final many = abilities.length > 1;
    return _Section(
      title: context.l10n.shelfWhatItBrings,
      // The installed copy can bring more than its offer said.
      child: _Growing(
        child: ValueListenableBuilder(
          valueListenable: motion.shown,
          builder: (context, shown, _) => ShelfGroup(
            selected: many && motion.picture.only == item.key
                ? abilities.indexOf(shown ?? abilities.first)
                : null,
            children: [
              for (final ability in abilities)
                _Row(
                  leading: Icon(ability.icon, size: 22, color: scheme.primary),
                  title: ability.brought(context.l10n, downloads: downloads),
                  selected: many ? ability == shown : null,
                  onTap: many ? () => page._choose(item, ability) : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How many songs in the history came from an extension, and the covers of
/// the last of them.
final _songsFromProvider = FutureProvider.autoDispose
    .family<({int count, List<String> covers}), String>((ref, id) {
      final copy = ref
          .read(extensionProvider)
          .extensions
          .where((extension) => extension.id == id)
          .firstOrNull;
      return HistoryDatabase.instance.songsFrom([
        id,
        ...?copy?.replacesBuiltInProviders,
      ]);
    });

class _Songs extends ConsumerWidget {
  const _Songs({required this.copy});

  final Extension copy;

  static const _cover = 44.0, _step = 25.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(_songsFromProvider(copy.id)).value;
    // The history answers after the page has opened.
    return SettingsRevealSlot(
      child: songs == null || songs.count == 0 ? null : _row(context, songs),
    );
  }

  Widget _row(BuildContext context, ({int count, List<String> covers}) songs) {
    final theme = Theme.of(context);
    final ground = settingsGroupColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: ShelfGroup(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.shelfSongsFromHere(songs.count),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: isDesktopPlatform ? 15.5 : 16.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (songs.covers.isNotEmpty)
                  SizedBox(
                    width: _cover + _step * (songs.covers.length - 1) + 4,
                    height: _cover + 4,
                    child: Stack(
                      children: [
                        for (final (index, cover)
                            in songs.covers.indexed.toList().reversed)
                          PositionedDirectional(
                            start: index * _step,
                            top: 0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: ground,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: CachedCoverImage(
                                  imageUrl: cover,
                                  width: _cover,
                                  height: _cover,
                                  borderRadius: BorderRadius.circular(11),
                                  errorWidget: (_, _, _) => const SizedBox(
                                    width: _cover,
                                    height: _cover,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The options of the extension itself.
class _Options extends StatelessWidget {
  const _Options({required this.copy});

  final Extension copy;

  @override
  Widget build(BuildContext context) => _Section(
    title: context.l10n.extensionSettings,
    child: ExtensionOptions(
      copy,
      key: ValueKey(copy.id),
      margin: EdgeInsets.zero,
    ),
  );
}

/// The addresses of an extension that uses many, in one row that opens.
class _Reach extends StatefulWidget {
  const _Reach({required this.addresses});

  final List<String> addresses;

  @override
  State<_Reach> createState() => _ReachState();
}

class _ReachState extends State<_Reach> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final motion = AppMotion.surface(context);
    final row = _Row(
      key: const ValueKey('addresses'),
      leading: Icon(Icons.language, size: 21, color: color),
      title: context.l10n.shelfMayReachCount(widget.addresses.length),
      subtitle: widget.addresses.join(', '),
      lines: _open ? 999 : 1,
      trailing: Icon(
        _open ? Icons.expand_less : Icons.expand_more,
        size: 24,
        color: color,
      ),
      onTap: () => setState(() => _open = !_open),
    );
    return Semantics(
      expanded: _open,
      child: motion.duration == Duration.zero
          ? row
          : AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: Alignment.topCenter,
              child: row,
            ),
    );
  }
}

/// Whether the service answers, and what the extension may use.
class _Connection extends ConsumerWidget {
  const _Connection({required this.item, required this.copy});

  final ShelfItem item;
  final Extension copy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final asking = ref.watch(
      shelfAskingProvider.select((asked) => asked.contains(item.id)),
    );
    final health = item.health;
    final status = health?.status ?? 'unknown';
    final answered = [
      for (final check
          in health?.checks ?? const <ExtensionHealthCheckStatus>[])
        if (check.latencyMs > 0) check.latencyMs,
    ];
    final checked = switch (health?.checkedAt) {
      null => null,
      final time => l10n.extensionLastChecked(
        TimeOfDay.fromDateTime(time.toLocal()).format(context),
      ),
    };
    final title = item.off
        ? l10n.shelfSwitchedOff
        : asking
        ? l10n.shelfAsking
        : switch (status) {
            'online' => l10n.extensionHealthOnline,
            'degraded' => l10n.extensionHealthDegraded,
            'offline' => l10n.shelfNotAnswering,
            _ => l10n.extensionHealthUnknown,
          };
    final wrong = !item.off && !asking && status == 'offline';
    void ask() => ref.read(shelfAskingProvider.notifier).ask(item.id);
    final addresses = [
      for (final permission in copy.permissions)
        if (_isAddress(permission)) permission.substring(8),
    ];
    return _Section(
      title: l10n.shelfConnection,
      // Each check has a row, once the service was asked.
      child: _Growing(
        child: ShelfGroup(
          children: [
            if (copy.hasServiceHealth)
              _Row(
                key: const ValueKey('connection'),
                tall: true,
                leading: asking && !item.off
                    ? AppLoadingIndicator(size: 24, color: scheme.primary)
                    : _Pulse(
                        color: item.off
                            ? scheme.outline
                            : wrong
                            ? scheme.error
                            : scheme.primary,
                        beats: !item.off && status == 'online',
                      ),
                title: title,
                color: wrong ? scheme.error : null,
                subtitle: item.off
                    ? null
                    : status == 'online' && answered.isNotEmpty
                    ? l10n.shelfAnswersIn(answered.reduce(math.max))
                    : checked,
                trailing: item.off
                    ? null
                    : ShelfButton(
                        label: l10n.shelfCheck,
                        height: 38,
                        color: scheme.secondaryContainer,
                        ink: scheme.onSecondaryContainer,
                        onPressed: asking ? null : ask,
                      ),
              ),
            if (!item.off && health != null && health.checks.length > 1)
              ...extensionCheckRows(health),
            if (addresses.length > 3) _Reach(addresses: addresses),
            for (final permission in copy.permissions)
              if (addresses.length <= 3 || !_isAddress(permission))
                _permission(context, permission),
          ],
        ),
      ),
    );
  }

  static bool _isAddress(String permission) =>
      permission.startsWith('network:') &&
      permission != 'network:*' &&
      permission != 'network:http';

  Widget _permission(BuildContext context, String permission) {
    final l10n = context.l10n;
    final (icon, words) = switch (permission) {
      'network:*' => (Icons.language, l10n.shelfMayReachAll),
      'network:http' => (
        Icons.warning_amber_outlined,
        l10n.extensionPermissionHttp,
      ),
      _ when permission.startsWith('network:') => (
        Icons.language,
        l10n.shelfMayReach(permission.substring(8)),
      ),
      'storage:enabled' => (Icons.folder_outlined, l10n.shelfMayKeepData),
      'file:enabled' => (Icons.save_alt, l10n.shelfMaySaveFiles),
      _ when permission.startsWith('storage:') => (
        Icons.folder_outlined,
        l10n.extensionPermissionStorage(permission.substring(8)),
      ),
      _ => (Icons.security, permission),
    };
    return _Row(
      leading: Icon(
        icon,
        size: 21,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: words,
    );
  }
}

/// A dot that beats with the picture while a service answers.
class _Pulse extends ConsumerWidget {
  const _Pulse({required this.color, required this.beats});

  final Color color;
  final bool beats;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RepaintBoundary(
    child: CustomPaint(
      size: const Size.square(26),
      painter: _PulsePainter(ref.watch(shelfMotionProvider), color, beats),
    ),
  );
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.motion, this.color, this.beats)
    : super(repaint: beats ? motion : null);

  final ShelfMotion motion;
  final Color color;
  final bool beats;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (beats) {
      final beat = (math.sin(motion.picture.clock * 2.6) + 1) / 2;
      canvas.drawCircle(
        center,
        6.5 + 6.5 * beat,
        Paint()..color = color.withValues(alpha: .28 * (1 - beat)),
      );
    }
    canvas.drawCircle(center, 6.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PulsePainter old) =>
      old.motion != motion || old.color != color || old.beats != beats;
}

/// The facts: where it comes from, what it works with and its own name.
class _Details extends ConsumerWidget {
  const _Details({required this.page, required this.item, required this.offer});

  final _ShelfExtensionPageState page;
  final ShelfItem item;
  final RepoExtension? offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final offer = this.offer;
    final least = offer?.minAppVersion ?? '';
    final from = offer == null
        ? ''
        : offer.registryName.isEmpty
        ? offer.registryUrl
        : offer.registryName;
    final changes =
        offer != null &&
        (offer.sources.length > 1 ||
            offer.sourceMissing && offer.sources.isNotEmpty);
    return _Section(
      title: l10n.nowPlayingDetails,
      child: ShelfGroup(
        children: [
          if (from.isNotEmpty)
            _Fact(
              key: const ValueKey('store-extension-repository'),
              name: l10n.storeExtensionRepository,
              value: from,
              tooltip: l10n.storeChangeRepoTooltip,
              onTap: changes
                  ? () => page.changeRepository(
                      offer,
                      onInstallSource: page._pickSource,
                    )
                  : null,
            ),
          if (least.isNotEmpty)
            _Fact(
              name: l10n.shelfWorksWith,
              value: l10n.shelfWorksWithVersion(least),
            ),
          _Fact(name: l10n.extensionId, value: item.id),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    super.key,
    required this.name,
    required this.value,
    this.tooltip,
    this.onTap,
  });

  final String name;
  final String value;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: isDesktopPlatform ? 46 : 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: Row(
          spacing: 16,
          children: [
            // Long names in large text leave room for the value.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .4,
              ),
              child: Text(
                name,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontSize: 15,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (onTap != null)
              Icon(Icons.unfold_more, size: 20, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return Tooltip(
      message: tooltip,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}
