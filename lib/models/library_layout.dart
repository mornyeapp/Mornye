import 'package:flutter/foundation.dart';

/// A row of the Mornye Library overview, in the order the overview ships.
/// Settings store the names, so renaming a value drops it from saved layouts.
/// The hidden set also decides whether Material shows the [otherAudio]
/// pages.
enum LibrarySection {
  playlists,
  artists,
  albums,
  songs,
  genres,
  folders,
  downloads,
  podcasts,
  audiobooks,
  radio;

  /// Podcasts, audiobooks and live radio: pages of the built-in player,
  /// which neither style offers while another app plays.
  static const otherAudio = [podcasts, audiobooks, radio];

  bool get needsBuiltInPlayer => otherAudio.contains(this);
}

/// Which Library overview rows show and in what order. The default value is
/// the overview as it ships: every row, in [LibrarySection] order.
@immutable
class LibraryLayout {
  const LibraryLayout({this.order = const [], this.hidden = const {}});

  /// Section names in the person's order. Names the app does not know are
  /// skipped, and sections missing from it follow at the end; see [sections].
  final List<String> order;

  /// Names of the sections the person unchecked.
  final Set<String> hidden;

  bool get isDefault => order.isEmpty && hidden.isEmpty;

  /// Every section in the person's order, then the ones the saved order does
  /// not name (a new one, or one a backup lacks) in their shipped order.
  List<LibrarySection> get sections {
    final byName = LibrarySection.values.asNameMap();
    final ordered = <LibrarySection>[];
    for (final name in order) {
      final section = byName[name];
      if (section != null && !ordered.contains(section)) ordered.add(section);
    }
    for (final section in LibrarySection.values) {
      if (!ordered.contains(section)) ordered.add(section);
    }
    return ordered;
  }

  /// The sections that show, in order. Never empty: a layout hiding every
  /// known section shows them all.
  List<LibrarySection> get shownSections {
    final shown = [
      for (final section in sections)
        if (shows(section)) section,
    ];
    return shown.isEmpty ? sections : shown;
  }

  /// [sections] without the pages of the built-in player when another app
  /// plays.
  List<LibrarySection> sectionsWith({required bool builtInPlayer}) => [
    for (final section in sections)
      if (builtInPlayer || !section.needsBuiltInPlayer) section,
  ];

  /// [shownSections] without the pages of the built-in player when another
  /// app plays. Never empty either.
  List<LibrarySection> shownSectionsWith({required bool builtInPlayer}) {
    final available = sectionsWith(builtInPlayer: builtInPlayer);
    final shown = [
      for (final section in available)
        if (shows(section)) section,
    ];
    return shown.isEmpty ? available : shown;
  }

  bool shows(LibrarySection section) => !hidden.contains(section.name);

  LibraryLayout withOrder(List<LibrarySection> sections) => LibraryLayout(
    order: [for (final section in sections) section.name],
    hidden: hidden,
  );

  LibraryLayout withVisible(LibrarySection section, bool visible) =>
      LibraryLayout(
        order: order,
        hidden: visible
            ? ({...hidden}..remove(section.name))
            : {...hidden, section.name},
      );

  /// Reads a saved layout. Anything unreadable is left out, so a damaged or
  /// newer backup still gives a usable overview.
  factory LibraryLayout.fromJson(Map<String, dynamic> json) {
    List<String> names(Object? value) => [
      if (value is List)
        for (final name in value)
          if (name is String) name,
    ];
    final hidden = names(json['hidden']).toSet();
    // A layout hiding every row would leave an empty overview.
    final hidesAll = LibrarySection.values.every(
      (section) => hidden.contains(section.name),
    );
    return LibraryLayout(
      order: names(json['order']),
      hidden: hidesAll ? const {} : hidden,
    );
  }

  Map<String, dynamic> toJson() => {
    'order': order,
    'hidden': hidden.toList()..sort(),
  };

  @override
  bool operator ==(Object other) =>
      other is LibraryLayout &&
      listEquals(order, other.order) &&
      setEquals(hidden, other.hidden);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(order), Object.hashAllUnordered(hidden));
}
