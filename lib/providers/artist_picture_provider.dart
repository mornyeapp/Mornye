import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/artist_snapshot_store.dart';

/// An artist's picture as their page showed it when last opened, read from
/// the saved page; null when none was saved. It never asks a provider.
final savedArtistPictureProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, artist) async {
      final saved = await ArtistSnapshotStore.instance.read(artist);
      final picture = saved?.coverUrl?.trim();
      return picture == null || picture.isEmpty ? null : picture;
    });
