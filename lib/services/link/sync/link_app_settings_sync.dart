import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/constants/language_choices.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/sync/link_sound_sync_handlers.dart';
import 'package:mornye/services/link/sync/link_sound_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sound_sync_runner.dart';
import 'package:mornye/services/link/sync/link_sound_sync_store.dart';

/// The app settings in [LinkAppSettingKeys], through the settings provider.
/// They travel while the phone's "Sync settings" switch is on.
class LinkAppSettingsAccess implements LinkSoundSettingsAccess {
  LinkAppSettingsAccess(this._ref);

  final Ref _ref;

  static LinkSoundValues _values(AppSettings settings) => {
    for (final MapEntry(:key, :value) in linkAppSettingValues(settings).entries)
      (LinkSoundKinds.appSetting, key): {'value': value},
  };

  @override
  late final LinkSoundValues defaults = _values(const AppSettings());

  @override
  Future<LinkSoundValues?> read() async {
    await _ref.read(settingsProvider.notifier).ensureLoaded();
    return _values(_ref.read(settingsProvider));
  }

  @override
  int? editedMs(LinkSoundId id) => null;

  @override
  Future<void> apply(List<LinkSoundItem> winners) async {
    final notifier = _ref.read(settingsProvider.notifier);
    for (final item in winners) {
      final value = item.data?['value'];
      switch (item.key) {
        // A language this build lacks stays as it is here.
        case LinkAppSettingKeys.locale
            when value is String &&
                supportedLanguageChoices.any((choice) => choice.$1 == value):
          notifier.setLocale(value);
        case LinkAppSettingKeys.lyricsTranslationLanguage when value is String:
          notifier.setLyricsTranslationLanguage(value);
        case LinkAppSettingKeys.lyricsTranslationSecondLanguage
            when value is String:
          notifier.setLyricsTranslationSecondLanguage(value);
        case LinkAppSettingKeys.lyricsAutoTranslate when value is bool:
          notifier.setLyricsAutoTranslate(value);
        case LinkAppSettingKeys.lyricsRomanize when value is bool:
          notifier.setLyricsRomanize(value);
        case LinkAppSettingKeys.lyricsRomanizedMainLine when value is bool:
          notifier.setLyricsRomanizedMainLine(value);
        case LinkAppSettingKeys.lyricsPreferBestTiming when value is bool:
          notifier.setLyricsPreferBestTiming(value);
        case LinkAppSettingKeys.playerShowTranslation when value is bool:
          notifier.setPlayerShowTranslation(value);
        case LinkAppSettingKeys.playerShowPronunciation when value is bool:
          notifier.setPlayerShowPronunciation(value);
        case LinkAppSettingKeys.skipBackSeconds when value is num:
          notifier.setSkipBackSeconds(value.toInt());
        case LinkAppSettingKeys.skipForwardSeconds when value is num:
          notifier.setSkipForwardSeconds(value.toInt());
        case LinkAppSettingKeys.resumeRewind when value is bool:
          notifier.setResumeRewind(value);
        case LinkAppSettingKeys.queueNoDuplicates when value is bool:
          notifier.setQueueNoDuplicates(value);
        case LinkAppSettingKeys.autoplay when value is bool:
          notifier.setAutoplay(value);
        case LinkAppSettingKeys.autoplayPersonalization when value is bool:
          notifier.setAutoplayPersonalization(value);
        case LinkAppSettingKeys.autoplayRandomness when value is num:
          notifier.setAutoplayRandomness(value.toDouble());
      }
    }
  }
}

/// The access this app's settings sync uses. Tests override it.
final linkAppSettingsAccessProvider = Provider<LinkSoundSettingsAccess>(
  LinkAppSettingsAccess.new,
);

/// This device's app settings sync state.
final linkAppSettingsSyncProvider = Provider<LinkSoundSync>(
  (ref) => LinkSoundSync(
    access: ref.watch(linkAppSettingsAccessProvider),
    kinds: LinkSoundKinds.appOnly,
    storage: const LinkSoundPreferencesStorage(name: 'link_app_sync_v1'),
  ),
);

/// The phone's "Sync settings" choice, off until turned on.
final linkAppSettingsSyncOptionProvider =
    NotifierProvider<LinkSoundSyncOptionNotifier, LinkSoundSyncOption>(
      () => LinkSoundSyncOptionNotifier(
        preference: LinkSoundSyncOptionNotifier.appKey,
      ),
    );

/// The app settings group ("Sync settings").
final linkAppSettingsSyncGroup = LinkSyncGroup(
  op: LinkSoundSyncOps.app,
  scope: LinkSyncScopes.app,
  label: 'app settings',
  option: linkAppSettingsSyncOptionProvider,
  sync: linkAppSettingsSyncProvider,
  edits: [
    settingsProvider.select(
      (settings) => linkSoundCanonical(linkAppSettingValues(settings)),
    ),
  ],
);

/// Runs the app settings group on phones; the app root keeps it alive.
final linkAppSettingsSyncRunnerProvider =
    NotifierProvider<LinkPreferenceSyncRunner, void>(
      () => LinkPreferenceSyncRunner(linkAppSettingsSyncGroup),
    );

final linkAppSettingsSyncRunnerForServerProvider =
    NotifierProvider.family<LinkPreferenceSyncRunner, void, String>(
      (serverId) =>
          LinkPreferenceSyncRunner(linkAppSettingsSyncGroup, serverId),
    );

/// Registers the app settings exchange on the host's [router] and watches
/// this device's own edits of them.
void registerLinkAppSettingsSyncHandlers(
  LinkHostRouter router,
  Ref ref, {
  required void Function() notifyPhones,
}) => registerLinkPreferenceHandlers(
  router,
  ref,
  linkAppSettingsSyncGroup,
  notifyPhones: notifyPhones,
);
