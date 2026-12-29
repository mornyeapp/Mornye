import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/extension.dart';
import 'package:mornye/services/link/desktop/link_downloads.dart';

Extension _extension(
  String id, {
  bool enabled = true,
  bool download = false,
  bool metadata = false,
  List<String> replaces = const [],
}) => Extension(
  id: id,
  name: id,
  displayName: id,
  version: '1.0.0',
  description: 'Example provider',
  enabled: enabled,
  status: 'loaded',
  hasDownloadProvider: download,
  hasMetadataProvider: metadata,
  capabilities: {if (replaces.isNotEmpty) 'replacesBuiltInProviders': replaces},
);

void main() {
  final extensions = ExtensionState(
    extensions: [
      _extension('example.catalog', metadata: true),
      _extension('example.store', download: true),
      _extension('example.backup', download: true),
      _extension('example.off', download: true, enabled: false),
      _extension('example.mirror', download: true, replaces: ['legacy']),
    ],
  );

  String resolve(
    String? requested, {
    String defaultService = 'example.store',
  }) => linkDownloadServiceFor(
    requested,
    defaultService: defaultService,
    extensions: extensions,
  );

  test('a hint that downloads here is used', () {
    expect(resolve('example.backup'), 'example.backup');
    expect(resolve(' EXAMPLE.BACKUP '), 'example.backup');
  });

  test('a metadata-only hint falls back to the default download service', () {
    expect(resolve('example.catalog'), 'example.store');
    expect(
      resolve('example.catalog', defaultService: 'example.backup'),
      'example.backup',
    );
  });

  test('a disabled or unknown hint falls back to the default', () {
    expect(resolve('example.off'), 'example.store');
    expect(resolve('example.unknown'), 'example.store');
  });

  test('a hint naming a replaced built-in provider uses its replacement', () {
    expect(resolve('legacy'), 'example.mirror');
  });

  test('no hint uses the default, and an unusable default the first one', () {
    expect(resolve(null), 'example.store');
    expect(resolve('  '), 'example.store');
    expect(resolve(null, defaultService: 'example.catalog'), 'example.store');
  });

  test('nothing to download with gives an empty service', () {
    expect(
      linkDownloadServiceFor(
        'example.catalog',
        defaultService: 'example.catalog',
        extensions: ExtensionState(
          extensions: [_extension('example.catalog', metadata: true)],
        ),
      ),
      isEmpty,
    );
  });

  test('Link and local downloads share the same ranked fallback', () {
    final ranked = extensions.copyWith(
      providerPriority: ['example.off', 'example.backup', 'example.backup'],
    );
    expect(ranked.downloadProviders().map((p) => p.id), [
      'example.backup',
      'example.store',
      'example.mirror',
    ]);
    expect(
      resolveEffectiveDownloadService('missing', ranked),
      'example.backup',
    );
    expect(
      linkDownloadServiceFor(
        'example.catalog',
        defaultService: 'missing',
        extensions: ranked,
      ),
      'example.backup',
    );
    expect(
      resolveEffectiveDownloadService('example.store', ranked),
      'example.store',
    );
  });

  test('queued downloads only switch to allowed active providers', () {
    final ranked = extensions.copyWith(providerPriority: ['example.backup']);
    String? queued(String id, bool automatic, List<String>? allowed) => ranked
        .queuedDownloadSelection(
          id,
          autoFallback: automatic,
          fallbackIds: allowed,
          savedQuality: 'LOSSLESS',
        )
        ?.service;
    expect(ranked.activeDownloadService('legacy'), 'example.mirror');
    expect(ranked.activeDownloadService('example.off'), isNull);
    expect(queued('example.store', true, []), 'example.store');
    expect(queued('example.off', false, null), isNull);
    expect(queued('example.off', true, []), isNull);
    expect(queued('example.off', true, ['example.catalog']), isNull);
    expect(queued('example.off', true, ['example.store']), 'example.store');
    expect(queued('example.off', true, null), 'example.backup');
  });

  test('single quality replaces only the implicit queue preference', () {
    const only = QualityOption(id: 'best', label: 'Best audio');
    final provider = _extension(
      'example.store',
      download: true,
      replaces: ['legacy'],
    );
    String? quality({
      List<QualityOption> options = const [only],
      String requested = 'example.store',
      String? override,
    }) =>
        ExtensionState(extensions: [provider.copyWith(qualityOptions: options)])
            .queuedDownloadSelection(
              requested,
              autoFallback: true,
              fallbackIds: null,
              savedQuality: 'LOSSLESS',
              qualityOverride: override,
            )
            ?.quality;

    expect(quality(), 'best');
    expect(quality(requested: 'legacy'), 'best');
    expect(quality(override: 'DEFAULT'), 'best');
    expect(quality(override: '  '), 'best');
    expect(quality(override: 'HIGH'), 'HIGH');
    expect(quality(requested: 'example.off'), 'LOSSLESS');
    expect(quality(options: []), 'LOSSLESS');
    expect(
      quality(
        options: const [
          only,
          QualityOption(id: 'HIGH', label: 'High'),
        ],
      ),
      'LOSSLESS',
    );
    for (final id in ['DEFAULT', '  ']) {
      expect(
        quality(
          options: [QualityOption(id: id, label: 'Default')],
        ),
        'LOSSLESS',
      );
    }
  });

  test('metadata uses its own priority when a catalog is missing', () {
    final ranked = ExtensionState(
      extensions: [
        ...extensions.extensions,
        _extension('example.more', metadata: true),
      ],
      providerPriority: const ['example.store'],
      metadataProviderPriority: const ['missing', 'example.more'],
    );
    expect(resolveEffectiveMetadataProvider('missing', ranked), 'example.more');
    expect(
      resolveEffectiveMetadataProvider('example.catalog', ranked),
      'example.catalog',
    );
  });
}
