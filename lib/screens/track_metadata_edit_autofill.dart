part of 'track_metadata_edit_sheet.dart';

class _AutoFillPreview {
  final Map<String, String> values;
  final String sourceName;
  final String? coverUrl;
  final String? headerVideoUrl;
  final String? coverPath;
  final String? coverTempDir;
  final ({int width, int height, int bytes})? coverDetails;

  const _AutoFillPreview({
    required this.values,
    required this.sourceName,
    this.coverUrl,
    this.headerVideoUrl,
    this.coverPath,
    this.coverTempDir,
    this.coverDetails,
  });
}

extension _EditMetadataSheetAutoFill on _EditMetadataSheetState {
  String _metadataProviderName(String? providerId) {
    final normalized = providerId?.trim() ?? '';
    if (normalized.isEmpty) {
      return context.l10n.editMetadataAutoFillSourceAutomatic;
    }
    final extensionState = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(extensionProvider);
    return extensionState.extensions
            .where((extension) => extension.id == normalized)
            .firstOrNull
            ?.displayName ??
        normalized;
  }

  Future<void> _showMetadataProviderPicker(List<Extension> providers) async {
    final currentId =
        providers.any(
          (extension) => extension.id == _selectedMetadataProviderId,
        )
        ? _selectedMetadataProviderId!
        : '';
    final selectedId =
        await _showEditorOptionPicker<({String id, String name})>(
          title: (sheetContext) => sheetContext.l10n.editMetadataAutoFillSource,
          options: (sheetContext) => [
            (
              id: '',
              name: sheetContext.l10n.editMetadataAutoFillSourceAutomatic,
            ),
            for (final extension in providers)
              (id: extension.id, name: extension.displayName),
          ],
          isSelected: (option) => option.id == currentId,
          label: (sheetContext, option) => option.name,
          icon: (sheetContext, option) => sheetContext.adaptiveIcon(
            option.id.isEmpty
                ? Icons.auto_awesome_outlined
                : Icons.extension_outlined,
          ),
          ellipsizeLabels: true,
          checkInSheetTheme: true,
        );

    if (!mounted || selectedId == null) return;
    _setState(() {
      _selectedMetadataProviderId = selectedId.id.isEmpty
          ? null
          : selectedId.id;
      _invalidateAutoFillPreview();
    });
  }

  void _invalidateAutoFillPreview() {
    _form.invalidateLookup();
    final preview = _autoFillPreview;
    _autoFillPreview = null;
    final coverPath = preview?.coverPath;
    if (coverPath != null) {
      _coverDetails.remove(coverPath);
      _coverDetailLoads.remove(coverPath);
    }
    final tempDir = preview?.coverTempDir;
    if (tempDir != null && tempDir.isNotEmpty) {
      unawaited(_covers.release(tempDir));
    }
  }

  void _selectAllFields() {
    _setState(() {
      _invalidateAutoFillPreview();
      _form.autoFillFields.addAll(MetadataEditorController.fieldKeys);
    });
  }

  void _selectEmptyFields() {
    _setState(() {
      _invalidateAutoFillPreview();
      _form.selectEmptyFields(
        hasCover: _hasValue(_currentCoverPath) || _hasValue(_selectedCoverPath),
      );
    });
  }

  void _selectNoFields() {
    _setState(() {
      _invalidateAutoFillPreview();
      _form.autoFillFields.clear();
    });
  }

  /// Looks the form's values up the way re-enrich does, so both rank and
  /// list results alike.
  Future<Map<String, dynamic>> _searchAutoFillCandidates({
    required Map<String, dynamic> request,
    required bool usesAutomaticProvider,
    required Extension? selectedProvider,
    required ExtensionState extensionState,
    bool allowVerificationRetry = true,
  }) async {
    try {
      return await PlatformBridge.reEnrichFile(request);
    } catch (error) {
      if (!allowVerificationRetry || !isExtensionVerificationRequired(error)) {
        rethrow;
      }

      final extensionId = usesAutomaticProvider
          ? extensionIdFromVerificationError(
              error,
              extensionState.extensions.map((extension) => extension.id),
            )
          : selectedProvider?.id;
      if (extensionId == null || extensionId.isEmpty) rethrow;

      _log.i(
        'Metadata autofill requires verification; waiting for $extensionId',
      );
      final verified = await openVerificationAndAwaitGrant(
        extensionId,
        browserMode: ProviderScope.containerOf(
          context,
          listen: false,
        ).read(settingsProvider).extensionVerificationBrowserMode,
      );
      if (!verified || !mounted) rethrow;

      return _searchAutoFillCandidates(
        request: request,
        usesAutomaticProvider: usesAutomaticProvider,
        selectedProvider: selectedProvider,
        extensionState: extensionState,
        allowVerificationRetry: false,
      );
    }
  }

  Future<Map<String, dynamic>?> _showAutoFillCandidatePicker({
    required List<Map<String, dynamic>> candidates,
    required String sourceName,
    required String currentTitle,
    required String currentArtist,
    required ExtensionState extensionState,
  }) => showReEnrichCandidateSheet(
    context,
    candidates: candidates,
    title: context.l10n.editMetadataAutoFillSource,
    subtitle: [
      currentTitle,
      currentArtist,
      sourceName,
    ].where((value) => value.trim().isNotEmpty).join(' · '),
    providerName: reEnrichProviderNames(extensionState),
  );

  Future<void> _fetchAutoFillPreview() async {
    if (_fetching || _saving) return;
    if (_form.autoFillFields.isEmpty) {
      _showSheetSnackBar(context.l10n.editMetadataAutoFillNoneSelected);
      return;
    }

    _setState(() {
      _fetching = true;
      _invalidateAutoFillPreview();
    });
    final generation = _form.beginLookup();
    bool isCurrent() => mounted && _form.isCurrent(generation);
    final currentValues = _form.values;
    final fields = Set<String>.of(_form.autoFillFields);
    final container = ProviderScope.containerOf(context, listen: false);
    final settingsNotifier = container.read(settingsProvider.notifier);

    try {
      final title = currentValues['title']!.trim();
      final artist = currentValues['artist']!.trim();
      final album = currentValues['album']!.trim();
      final albumArtist = currentValues['album_artist']!.trim();
      final searchArtist = primaryArtistName(artist, albumArtist: albumArtist);
      final currentIsrc = currentValues['isrc']!.trim().toUpperCase();
      final configuredProviderId = _selectedMetadataProviderId?.trim();
      final extensionState = container.read(extensionProvider);
      final selectedProvider = configuredProviderId == null
          ? null
          : extensionState.extensions
                .where(
                  (extension) =>
                      extension.id == configuredProviderId &&
                      extension.enabled &&
                      extension.hasMetadataProvider,
                )
                .firstOrNull;
      final selectedProviderId = selectedProvider?.id;
      final usesAutomaticProvider =
          selectedProviderId == null || selectedProviderId.isEmpty;
      final needsTrackLookup = fields.any((key) => key != 'lyrics');
      final lyricsExtensionId =
          configuredProviderId == null ||
              !MetadataAutofillService.lyricsOnly(fields)
          ? null
          : extensionState
                .lyricsExtensions(
                  container.read(settingsProvider).lyricsProviders,
                )
                .where((extension) => extension.id == configuredProviderId)
                .firstOrNull
                ?.id;
      Map<String, dynamic>? best;

      final queryParts = <String>[];
      if (title.isNotEmpty) queryParts.add(title);
      if (searchArtist.isNotEmpty) queryParts.add(searchArtist);
      if (queryParts.isEmpty && album.isNotEmpty) queryParts.add(album);

      if (needsTrackLookup && queryParts.isEmpty) {
        // Nothing to search with: no search ran.
        if (mounted) {
          _showSheetSnackBar(context.l10n.editMetadataAutoFillNeedsQuery);
        }
        return;
      }

      if (needsTrackLookup) {
        final response = await _searchAutoFillCandidates(
          request: {
            'file_path': widget.filePath,
            'spotify_id': widget.sourceTrackId ?? '',
            'track_name': title,
            'artist_name': artist,
            'album_name': album,
            'album_artist': albumArtist,
            'isrc': currentIsrc,
            'duration_ms': widget.durationMs,
            'search_online': true,
            'preview_only': true,
            'include_candidates': true,
            if (!usesAutomaticProvider) 'provider_ids': [selectedProviderId],
          },
          usesAutomaticProvider: usesAutomaticProvider,
          selectedProvider: selectedProvider,
          extensionState: extensionState,
        );

        if (!mounted || !isCurrent()) return;

        final candidates = reEnrichCandidates(response['candidates']);
        if (candidates.isEmpty) {
          _showSheetSnackBar(
            _autofill.orderedProviders(extensionState).isEmpty
                ? context.l10n.editMetadataAutoFillNoProvider
                : context.l10n.editMetadataAutoFillNoResults,
          );
          return;
        }

        if (usesAutomaticProvider) {
          // The first result is the one an automatic re-enrich applies,
          // when any fits well enough.
          best =
              ReEnrichMatch.fromWire(response['auto_match']) ==
                  ReEnrichMatch.none
              ? null
              : candidates.first;
        } else {
          best = await _showAutoFillCandidatePicker(
            candidates: candidates,
            sourceName: _metadataProviderName(selectedProviderId),
            currentTitle: title,
            currentArtist: searchArtist,
            extensionState: extensionState,
          );
          if (!mounted || !isCurrent() || best == null) return;
        }

        if (best == null) {
          _showSheetSnackBar(context.l10n.editMetadataAutoFillNoResults);
          return;
        }

        best = await _autofill.resolveDetails(
          best,
          providerId: usesAutomaticProvider
              ? best['provider_id']?.toString().trim() ?? ''
              : selectedProviderId,
          includeCover: fields.contains('cover'),
        );
      }

      final selectedBest = best;
      if (needsTrackLookup && selectedBest == null) {
        throw StateError('No metadata match resolved for auto-fill');
      }

      final result = await _autofill.enrich(
        selectedBest,
        currentValues: currentValues,
        fields: fields,
        providerId: selectedProviderId,
        sourceTrackId: widget.sourceTrackId,
        durationMs: widget.durationMs,
        syncLyricsSettings: settingsNotifier.syncLyricsSettingsToBackend,
        isCurrent: isCurrent,
        lyricsExtensionId: lyricsExtensionId,
      );
      if (!mounted || !isCurrent() || result == null) return;
      final availableValues = result.values;
      final coverUrl = result.coverUrl;
      final hasSelectedValue = _form.autoFillFields.any(
        (key) => key == 'cover'
            ? coverUrl != null && coverUrl.isNotEmpty
            : availableValues.containsKey(key),
      );
      if (!hasSelectedValue) {
        _showSheetSnackBar(context.l10n.editMetadataAutoFillNoResults);
        return;
      }

      final coverPreview =
          _form.autoFillFields.contains('cover') &&
              coverUrl != null &&
              coverUrl.isNotEmpty
          ? await _covers.download(coverUrl)
          : null;
      if (!mounted || !isCurrent()) {
        if (coverPreview != null) {
          await _covers.release(coverPreview.tempDir);
        }
        return;
      }

      final resolvedSourceName = result.lyricsSource?.isNotEmpty == true
          ? result.lyricsSource!
          : _metadataProviderName(result.sourceId);
      _setState(() {
        _autoFillPreview = _AutoFillPreview(
          values: availableValues,
          sourceName: resolvedSourceName,
          coverUrl: coverUrl?.isNotEmpty == true ? coverUrl : null,
          headerVideoUrl: result.headerVideoUrl,
          coverPath: coverPreview?.path,
          coverTempDir: coverPreview?.tempDir,
          coverDetails: coverPreview?.details,
        );
        if (coverPreview?.details case final details?) {
          _coverDetails[coverPreview!.path] = details;
        }
      });
    } catch (e, stackTrace) {
      _log.e('Metadata auto-fill failed: $e', e, stackTrace);
      if (mounted && isCurrent()) {
        _showSheetSnackBar(
          context.l10n.snackbarError(context.friendlyError(e)),
        );
      }
    } finally {
      if (mounted) _setState(() => _fetching = false);
    }
  }

  Future<void> _applyAutoFillPreview() async {
    final preview = _autoFillPreview;
    if (preview == null || _saving || _fetching) return;

    _setState(() => _fetching = true);
    try {
      var filledCount = _form.apply(preview.values);
      var coverDownloadFailed = false;

      if (_form.autoFillFields.contains('cover') && preview.coverUrl != null) {
        var coverPath = preview.coverPath;
        var coverTempDir = preview.coverTempDir;
        var coverDetails = preview.coverDetails;
        if (coverPath == null ||
            coverTempDir == null ||
            !await File(coverPath).exists()) {
          final downloaded = await _covers.download(preview.coverUrl!);
          coverPath = downloaded?.path;
          coverTempDir = downloaded?.tempDir;
          coverDetails = downloaded?.details;
        }
        if (coverPath != null && coverTempDir != null) {
          await _cleanupSelectedCoverTemp();
          if (mounted) {
            _selectedCoverPath = coverPath;
            _selectedCoverTempDir = coverTempDir;
            _selectedCoverName = EditMetadataSheet._onlineCoverSentinel;
            _selectedMotionArtworkUrl = preview.headerVideoUrl;
            if (coverDetails != null) {
              _coverDetails[coverPath] = coverDetails;
            } else {
              unawaited(_loadCoverDetails(coverPath));
            }
            filledCount++;
          }
        } else {
          coverDownloadFailed = true;
        }
      }

      if (!mounted) return;
      _setState(() {
        if (filledCount > 0) {
          final previewCoverWasTransferred =
              preview.coverPath != null &&
              preview.coverPath == _selectedCoverPath;
          if (previewCoverWasTransferred) {
            _autoFillPreview = null;
          } else {
            _invalidateAutoFillPreview();
          }
        }
      });
      _showSheetSnackBar(
        coverDownloadFailed
            ? context.l10n.updateDownloadFailed
            : filledCount > 0
            ? context.l10n.editMetadataAutoFillDoneFromSource(
                filledCount,
                preview.sourceName,
              )
            : context.l10n.editMetadataAutoFillNoResults,
      );
    } catch (e) {
      if (mounted) {
        _showSheetSnackBar(
          context.l10n.snackbarError(context.friendlyError(e)),
        );
      }
    } finally {
      if (mounted) _setState(() => _fetching = false);
    }
  }

  void _setAutoFillField(String key, bool selected) {
    _setState(() {
      _invalidateAutoFillPreview();
      if (selected) {
        _form.autoFillFields.add(key);
      } else {
        _form.autoFillFields.remove(key);
      }
    });
  }

  /// The auto-fill group of the info layout: the fields as checkboxes in
  /// the field column, small push buttons and the preview as labeled rows.
  Widget _buildDesktopAutoFillSection(ColorScheme cs) {
    final busy = _fetching || _saving;
    Widget field(Widget child, {double top = 0}) => Padding(
      padding: EdgeInsetsDirectional.only(
        start: metadataEditorLabelWidth + desktopInfoLabelGap,
        top: top,
      ),
      child: Align(alignment: AlignmentDirectional.centerStart, child: child),
    );
    return MetadataEditorSectionCard(
      colorScheme: widget.colorScheme,
      icon: Icons.travel_explore,
      title: context.l10n.editMetadataAutoFill,
      onHeaderTap: () => _setState(() => _showAutoFill = !_showAutoFill),
      expanded: _showAutoFill,
      children: [
        if (_showAutoFill) ...[
          Text(
            context.l10n.editMetadataAutoFillDesc,
            style: desktopInfoNoteStyle(context),
          ),
          const SizedBox(height: 10),
          Consumer(
            builder: (context, ref, _) {
              final extensionState = ref.watch(extensionProvider);
              final providers =
                  MetadataAutofillService.lyricsOnly(_form.autoFillFields)
                  ? extensionState.lyricsExtensions(
                      ref.watch(
                        settingsProvider.select((s) => s.lyricsProviders),
                      ),
                    )
                  : _autofill.orderedProviders(extensionState);
              final selectedId =
                  providers.any(
                    (extension) => extension.id == _selectedMetadataProviderId,
                  )
                  ? _selectedMetadataProviderId
                  : null;
              return MetadataEditorSelectionField(
                colorScheme: widget.colorScheme,
                label: context.l10n.editMetadataAutoFillSource,
                value: _metadataProviderName(selectedId),
                enabled: !busy,
                onTap: () => _showMetadataProviderPicker(providers),
              );
            },
          ),
          field(
            top: 4,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, onTap) in [
                  (context.l10n.editMetadataSelectAll, _selectAllFields),
                  (context.l10n.editMetadataSelectEmpty, _selectEmptyFields),
                  (context.l10n.editMetadataSelectNone, _selectNoFields),
                ])
                  MetadataEditorQuickSelectButton(
                    label: label,
                    onTap: onTap,
                    cs: cs,
                    fetching: _fetching,
                  ),
              ],
            ),
          ),
          field(
            top: 12,
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                for (final key in MetadataEditorController.fieldKeys)
                  SizedBox(
                    width: 132,
                    child: DesktopCheckRow(
                      title: _fieldLabel(key),
                      value: _form.autoFillFields.contains(key),
                      onChanged: _fetching
                          ? null
                          : (selected) => _setAutoFillField(key, selected),
                    ),
                  ),
              ],
            ),
          ),
          field(
            top: 14,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SettingsFormPushButton(
                  title: _fetching
                      ? context.l10n.editMetadataAutoFillSearching
                      : context.l10n.editMetadataAutoFillFind,
                  onPressed: busy ? null : _fetchAutoFillPreview,
                ),
                SettingsFormPushButton(
                  title: context.l10n.editMetadataMusicBrainzButton,
                  onPressed: busy || _fetchingMusicBrainz
                      ? null
                      : _fetchFromMusicBrainz,
                ),
                if (_fetchingMusicBrainz)
                  const AppLoadingIndicator(size: 12, strokeWidth: 1.5),
              ],
            ),
          ),
          if (_autoFillPreview case final preview?) ...[
            const SizedBox(height: 16),
            _buildAutoFillPreview(cs, preview),
          ],
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildAutoFillSection(ColorScheme cs) {
    if (desktopInfoLayout(context)) return _buildDesktopAutoFillSection(cs);
    final phone = materialPhoneLayout(context);
    final description = Text(
      context.l10n.editMetadataAutoFillDesc,
      style: Theme.of(
        context,
      ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
    );
    final quickSelect = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        MetadataEditorQuickSelectButton(
          label: context.l10n.editMetadataSelectAll,
          onTap: _selectAllFields,
          cs: cs,
          fetching: _fetching,
        ),
        MetadataEditorQuickSelectButton(
          label: context.l10n.editMetadataSelectEmpty,
          onTap: _selectEmptyFields,
          cs: cs,
          fetching: _fetching,
        ),
        MetadataEditorQuickSelectButton(
          label: context.l10n.editMetadataSelectNone,
          onTap: _selectNoFields,
          cs: cs,
          fetching: _fetching,
        ),
      ],
    );
    final fieldChips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: MetadataEditorController.fieldKeys.map((key) {
        final selected = _form.autoFillFields.contains(key);
        if (context.isMornye) {
          return MornyeFilterChip(
            label: _fieldLabel(key),
            selected: selected,
            icon: selected
                ? CupertinoIcons.checkmark_circle_fill
                : CupertinoIcons.circle,
            onTap: _fetching
                ? null
                : () => _setState(() {
                    _invalidateAutoFillPreview();
                    if (selected) {
                      _form.autoFillFields.remove(key);
                    } else {
                      _form.autoFillFields.add(key);
                    }
                  }),
          );
        }
        return AppChoiceChip(
          label: Text(_fieldLabel(key)),
          selected: selected,
          onSelected: _fetching
              ? null
              : (val) {
                  _setState(() {
                    _invalidateAutoFillPreview();
                    if (val) {
                      _form.autoFillFields.add(key);
                    } else {
                      _form.autoFillFields.remove(key);
                    }
                  });
                },
        );
      }).toList(),
    );
    return MetadataEditorSectionCard(
      colorScheme: widget.colorScheme,
      icon: Icons.travel_explore,
      title: context.l10n.editMetadataAutoFill,
      onHeaderTap: () => _setState(() => _showAutoFill = !_showAutoFill),
      expanded: _showAutoFill,
      boxed: true,
      children: [
        if (_showAutoFill) ...[
          if (phone)
            // Lined up with the section label above.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: description,
            )
          else
            description,
          const SizedBox(height: 12),
          Consumer(
            builder: (context, ref, _) {
              final extensionState = ref.watch(extensionProvider);
              final providers =
                  MetadataAutofillService.lyricsOnly(_form.autoFillFields)
                  ? extensionState.lyricsExtensions(
                      ref.watch(
                        settingsProvider.select((s) => s.lyricsProviders),
                      ),
                    )
                  : _autofill.orderedProviders(extensionState);
              final selectedProviderIsAvailable = providers.any(
                (extension) => extension.id == _selectedMetadataProviderId,
              );
              final selectedId = selectedProviderIsAvailable
                  ? _selectedMetadataProviderId
                  : null;
              return MetadataEditorSelectionField(
                colorScheme: widget.colorScheme,
                label: context.l10n.editMetadataAutoFillSource,
                value: _metadataProviderName(selectedId),
                enabled: !_fetching && !_saving,
                onTap: () => _showMetadataProviderPicker(providers),
              );
            },
          ),
          if (phone)
            // The neutral chips need the group's fill to show on a sheet.
            SettingsGroup(
              connected: true,
              margin: EdgeInsets.zero,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      quickSelect,
                      const SizedBox(height: 12),
                      fieldChips,
                    ],
                  ),
                ),
              ],
            )
          else ...[
            quickSelect,
            const SizedBox(height: 12),
            fieldChips,
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: AppActionButton(
              glass: false,
              // A phone keeps the one filled button for Save.
              tonal: phone,
              // With no field chosen a tap says to choose one.
              onPressed: (_fetching || _saving) ? null : _fetchAutoFillPreview,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              // The button is disabled while fetching, so the spinner uses
              // the disabled foreground role instead of a fixed white.
              icon: _fetching
                  ? AppLoadingIndicator(
                      size: 16,
                      strokeWidth: 2,
                      color: cs.onSurfaceVariant,
                    )
                  : Icon(context.adaptiveIcon(Icons.auto_fix_high)),
              label: Text(
                _fetching
                    ? context.l10n.editMetadataAutoFillSearching
                    : context.l10n.editMetadataAutoFillFind,
              ),
            ),
          ),
          if (_autoFillPreview case final preview?) ...[
            const SizedBox(height: 12),
            _buildAutoFillPreview(cs, preview),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: AppActionButton(
              outlined: true,
              glass: false,
              tonal: true,
              onPressed: (_fetching || _fetchingMusicBrainz || _saving)
                  ? null
                  : _fetchFromMusicBrainz,
              style: OutlinedButton.styleFrom(
                backgroundColor: phone ? null : cs.surfaceContainerHigh,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: _fetchingMusicBrainz
                  ? const AppLoadingIndicator(size: 16, strokeWidth: 2)
                  : Icon(context.adaptiveIcon(Icons.library_music_outlined)),
              label: Text(context.l10n.editMetadataMusicBrainzButton),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildAutoFillPreview(ColorScheme cs, _AutoFillPreview preview) {
    final previewFields = _form.autoFillFields
        .where((key) {
          if (key == 'cover') return preview.coverUrl != null;
          return preview.values.containsKey(key);
        })
        .toList(growable: false);

    if (desktopInfoLayout(context)) {
      // A 13pt subheading, the cover framed in the field column and the
      // values beside the form's labels; the Cover row states its size.
      const indent = metadataEditorLabelWidth + desktopInfoLabelGap;
      final label = desktopInfoNoteStyle(context);
      final value = desktopInfoValueStyle(context);
      final dpr = MediaQuery.devicePixelRatioOf(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: indent),
            child: Text(
              context.l10n.editMetadataAutoFillPreview(preview.sourceName),
              style: value.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 6),
          if (preview.coverPath case final coverPath?)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: indent,
                bottom: 8,
              ),
              child: Container(
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: cs.onSurface.withValues(alpha: 0.15),
                    width: 0.5,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.file(
                    File(coverPath),
                    width: 96,
                    height: 96,
                    fit: BoxFit.cover,
                    cacheWidth: (96 * dpr).round(),
                    cacheHeight: (96 * dpr).round(),
                    filterQuality: FilterQuality.low,
                    semanticLabel:
                        context.l10n.editMetadataAutoFillCoverAvailable,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          for (final key in previewFields)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: metadataEditorLabelWidth,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 1.5),
                      child: Text(
                        _fieldLabel(key),
                        textAlign: TextAlign.end,
                        style: label,
                      ),
                    ),
                  ),
                  const SizedBox(width: desktopInfoLabelGap),
                  Expanded(
                    child: Text(
                      key == 'cover'
                          ? switch (preview.coverDetails) {
                              final details? =>
                                '${details.width} × ${details.height} px · '
                                    '${_formatCoverBytes(details.bytes)}',
                              null =>
                                context.l10n.editMetadataAutoFillCoverAvailable,
                            }
                          : preview.values[key]!,
                      maxLines: key == 'lyrics' ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: value,
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: indent, top: 8),
            child: SettingsFormPushButton(
              title: context.l10n.editMetadataAutoFillApply,
              onPressed: (_fetching || _saving) ? null : _applyAutoFillPreview,
            ),
          ),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: context.isMornye
          ? const EdgeInsets.symmetric(vertical: 12)
          : const EdgeInsets.all(12),
      decoration: context.isMornye
          ? null
          : BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: cs.outlineVariant),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                context.adaptiveIcon(Icons.fact_check_outlined),
                size: 18,
                color: cs.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.editMetadataAutoFillPreview(preview.sourceName),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (preview.coverPath case final coverPath?) ...[
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(
                  File(coverPath),
                  width: 112,
                  height: 112,
                  fit: BoxFit.cover,
                  cacheWidth: (112 * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  cacheHeight: (112 * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  filterQuality: FilterQuality.low,
                  semanticLabel:
                      context.l10n.editMetadataAutoFillCoverAvailable,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
            if (preview.coverDetails case final details?) ...[
              const SizedBox(height: 6),
              Center(
                child: Text(
                  '${details.width} × ${details.height} px · '
                  '${_formatCoverBytes(details.bytes)}',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
          ],
          ...previewFields.map((key) {
            final details = preview.coverDetails;
            final value = key == 'cover'
                ? details != null
                      ? '${details.width} × ${details.height} px · '
                            '${_formatCoverBytes(details.bytes)}'
                      : context.l10n.editMetadataAutoFillCoverAvailable
                : preview.values[key]!;
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 104,
                    child: Text(
                      _fieldLabel(key),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      maxLines: key == 'lyrics' ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: AppActionButton(
              outlined: context.isMornye,
              glass: false,
              onPressed: (_fetching || _saving) ? null : _applyAutoFillPreview,
              icon: const Icon(Icons.check),
              label: Text(context.l10n.editMetadataAutoFillApply),
            ),
          ),
        ],
      ),
    );
  }

  /// Fills genre and album artist from MusicBrainz (keyed by ISRC) as
  /// editable suggestions; nothing is saved until the user taps Save.
  Future<void> _fetchFromMusicBrainz() async {
    if (_saving || _fetching || _fetchingMusicBrainz) return;
    final isrc = _form['isrc']!.text.trim();
    if (isrc.isEmpty) {
      _showSheetSnackBar(context.l10n.editMetadataMusicBrainzNeedsIsrc);
      return;
    }
    _setState(() => _fetchingMusicBrainz = true);
    final generation = _form.beginLookup();
    try {
      final tags = await PlatformBridge.fetchMusicBrainzTags(
        isrc: isrc,
        albumName: _form['album']!.text.trim(),
      );
      if (!mounted || !_form.isCurrent(generation)) return;
      var filled = 0;
      if (tags.genre.isNotEmpty) {
        _form['genre']!.text = tags.genre;
        filled++;
      }
      if (tags.albumArtist.isNotEmpty) {
        _form['album_artist']!.text = tags.albumArtist;
        filled++;
      }
      _showSheetSnackBar(
        filled > 0
            ? context.l10n.editMetadataMusicBrainzFilled
            : context.l10n.editMetadataMusicBrainzNothing,
      );
    } catch (_) {
      if (mounted) {
        _showSheetSnackBar(context.l10n.editMetadataMusicBrainzNothing);
      }
    } finally {
      if (mounted) _setState(() => _fetchingMusicBrainz = false);
    }
  }
}
