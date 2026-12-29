import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';

/// One extension of the page: what a repository offers, the copy that is
/// installed, or both.
@immutable
class ShelfItem {
  ShelfItem({this.offer, this.copy, this.health, this.busy = false})
    : assert(offer != null || copy != null),
      abilities = copy != null
          ? ExtensionAbility.installedIn(copy, offer)
          : ExtensionAbility.offeredBy(offer!);

  final RepoExtension? offer;
  final Extension? copy;
  final ExtensionHealthStatus? health;

  /// Whether it installs or updates now.
  final bool busy;

  final List<ExtensionAbility> abilities;

  String get id => copy?.id ?? offer!.id;
  String get key => id.toLowerCase();

  String get name {
    final name = copy?.displayName ?? '';
    return name.isNotEmpty ? name : offer?.displayName ?? id;
  }

  String get description {
    final offered = offer?.description.trim() ?? '';
    return offered.isNotEmpty ? offered : copy?.description.trim() ?? '';
  }

  bool get installed => copy != null || (offer?.isInstalled ?? false);
  bool get enabled => copy?.enabled ?? true;

  /// One that could not start is off too, but that is not what to say.
  bool get off => installed && !enabled && !broken;

  bool get hasUpdate =>
      installed && (offer?.hasUpdate ?? false) && !offer!.requiresNewerApp;

  /// The version waiting in a repository, or the one that is installed.
  String get version =>
      installed ? copy?.version ?? offer?.installedVersion ?? '' : newest;
  String get newest => offer?.version ?? copy?.version ?? '';

  bool get broken => copy?.status == 'error';

  /// Whether its service was asked and did not answer.
  bool get silent =>
      installed && enabled && !broken && health?.status == 'offline';

  bool get troubled => broken || silent;

  bool brings(ExtensionAbility? ability) =>
      ability == null || abilities.contains(ability);

  /// What it brings, in a few words for its row.
  String summary(AppLocalizations l10n) => abilities.isEmpty
      ? description.split('\n').first
      : abilities.map((ability) => ability.title(l10n)).join(', ');

  static final _breaks = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Whether every word of [query] starts a word of this extension.
  bool matches(String query, AppLocalizations l10n) {
    final asked = query.toLowerCase().split(_breaks).where((w) => w.isNotEmpty);
    if (asked.isEmpty) return true;
    final words = [
      name,
      id,
      offer?.name ?? '',
      description,
      ...?offer?.tags,
      for (final ability in abilities) ability.title(l10n),
    ].join(' ').toLowerCase().split(_breaks);
    return asked.every((part) => words.any((word) => word.startsWith(part)));
  }

  @override
  bool operator ==(Object other) =>
      other is ShelfItem &&
      identical(other.offer, offer) &&
      identical(other.copy, copy) &&
      identical(other.health, health) &&
      other.busy == busy;

  @override
  int get hashCode => Object.hash(offer, copy, health, busy);
}

/// Everything the repositories offer and everything installed, in the order
/// of the repositories. Extensions from a file come first: only this device
/// has them.
final shelfItemsProvider = Provider<List<ShelfItem>>((ref) {
  final (offers, busy) = ref.watch(
    repoProvider.select((state) => (state.extensions, state.busyIds)),
  );
  final (copies, health) = ref.watch(
    extensionProvider.select(
      (state) => (state.extensions, state.healthStatuses),
    ),
  );
  final waiting = {for (final copy in copies) copy.id.toLowerCase(): copy};
  final listed = [
    for (final offer in offers)
      () {
        final copy = waiting.remove(offer.id.toLowerCase());
        return ShelfItem(
          offer: offer,
          copy: copy,
          health: copy == null ? null : health[copy.id],
          busy: busy.contains(offer.id),
        );
      }(),
  ];
  return List.unmodifiable([
    for (final copy in waiting.values)
      ShelfItem(copy: copy, health: health[copy.id]),
    ...listed,
  ]);
});

/// The extension called [id], or null while nothing knows it.
final shelfItemProvider = Provider.family<ShelfItem?, String>((ref, id) {
  final key = id.toLowerCase();
  return ref
      .watch(shelfItemsProvider)
      .where((item) => item.key == key)
      .firstOrNull;
});
