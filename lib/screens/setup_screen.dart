import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/backup_restore_flow.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:go_router/go_router.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/services/saf_migration_prompt_store.dart';
import 'package:mornye/services/setup_progress_store.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_flow.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/constants/language_choices.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';
import 'package:mornye/utils/logger.dart';

part 'setup_steps.dart';

final _log = AppLogger('SetupScreen');

// Height of the back-button/progress header row above the PageView
// (16 vertical padding * 2 + 48 button).
const _headerHeight = 80.0;

// Welcome, language and folder: the steps of Android TV.
const _totalSteps = 3;

class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen>
    with WidgetsBindingObserver
    implements OnboardingSetup {
  final _progressStore = SetupProgressStore();
  final _platform = defaultTargetPlatform;
  // Desktop has no runtime storage permission: setup skips that step and
  // picks a plain folder.
  final _isDesktop = isDesktopPlatform;
  PageController? _pageController;
  final ScrollController _languageScrollController = ScrollController();
  late final Future<void> _initialization;
  StreamSubscription<void>? _folderSelectionSubscription;
  Future<void>? _folderRecovery;
  bool _initializing = true;
  int _currentStep = 0;

  /// The step of the first run anywhere but on Android TV.
  OnboardingPage? _page;

  String _selectedLocale = 'system';
  bool _storagePermissionGranted = false;
  bool _notificationPermissionGranted = false;
  bool _nearbyGranted = false;
  String? _selectedDirectory;
  String? _selectedDirectoryBookmark;
  String? _selectedTreeUri;

  /// The folder a computer offers before the person chooses one.
  String? _desktopDefaultDirectory;

  /// Folders dropped onto the window together with the chosen one. They only
  /// join the Library.
  List<String> _moreDirectories = const [];

  /// Songs counted so far in the folders of a computer.
  int _songsFound = 0;
  bool _isLoading = false;
  bool _restoringBackup = false;

  /// Set while the page turns to another step; the buttons stay as they are.
  bool _turning = false;

  /// Whether setup restored a backup, which also skips the tutorial.
  bool _backupRestored = false;
  int _androidSdkVersion = 0;

  /// Whether the person chose the folder themselves. Such a folder also
  /// becomes a Library folder; the app's own default holds no music yet.
  bool get _folderIsOwnChoice {
    final folder = _selectedDirectory;
    if (folder == null) return false;
    if (_isDesktop) return folder != _desktopDefaultDirectory;
    return switch (_platform) {
      TargetPlatform.android => _selectedTreeUri?.isNotEmpty ?? false,
      TargetPlatform.iOS => _selectedDirectoryBookmark?.isNotEmpty ?? false,
      _ => false,
    };
  }

  /// Android 17 asks for Nearby devices before LAN access, which Mornye Link
  /// and network storage need. Earlier releases allow it without asking.
  bool get _asksNearby =>
      _platform == TargetPlatform.android &&
      !isAndroidTv &&
      _androidSdkVersion >= 37;

  void _setState(VoidCallback fn) => setState(fn);

  @override
  List<SetupTicket> get tickets => [
    if (_platform == TargetPlatform.android) ...[
      SetupTicket.storage,
      if (_androidSdkVersion >= 33) SetupTicket.notifications,
      if (_asksNearby) SetupTicket.nearby,
    ],
  ];

  @override
  bool isAllowed(SetupTicket ticket) => switch (ticket) {
    SetupTicket.storage => _storagePermissionGranted,
    SetupTicket.notifications => _notificationPermissionGranted,
    SetupTicket.nearby => _nearbyGranted,
  };

  @override
  Future<void> allow(SetupTicket ticket) => switch (ticket) {
    SetupTicket.storage => _requestStoragePermission(),
    SetupTicket.notifications => _requestNotificationPermission(),
    SetupTicket.nearby => _requestNearbyDevices(),
  };

  @override
  String? get folder => _selectedDirectory;

  @override
  bool get folderIsOwnChoice => _folderIsOwnChoice;

  @override
  Future<void> chooseFolder() => _selectDirectory();

  @override
  Future<void> useDefaultFolder() async {
    if (_isLoading) return;
    final folder = _isDesktop
        ? _desktopDefaultDirectory
        : await _getDefaultDirectory();
    if (!mounted) return;
    setState(() {
      _selectedTreeUri = '';
      _selectedDirectoryBookmark = null;
      _selectedDirectory = folder;
      _moreDirectories = const [];
      _songsFound = 0;
    });
    await _saveProgress();
  }

  @override
  Future<void> takeFolders(List<String> paths) async {
    if (paths.isEmpty) return;
    _takeDesktopDirectory(paths.first, more: paths.sublist(1));
    await _saveProgress();
  }

  @override
  Stream<int> countSongs() async* {
    final chosen = _selectedDirectory;
    if (chosen == null) return;
    var songs = 0;
    for (final path in [chosen, ..._moreDirectories]) {
      final folder = Directory(path);
      if (!await folder.exists()) continue;
      // A folder inside that may not be read counts as empty.
      final files = folder
          .list(recursive: true, followLinks: false)
          .handleError((Object _) {});
      await for (final file in files) {
        if (file is! File || audioFormatForPath(file.path) == null) continue;
        if (p.basename(file.path).startsWith('.')) continue;
        songs++;
        if (chosen == _selectedDirectory) _songsFound = songs;
        if (songs % 20 == 0) yield songs;
      }
    }
    yield songs;
  }

  @override
  String get locale => _selectedLocale;

  @override
  void chooseLocale(String code) => _onLanguageSelected(code);

  @override
  bool get backupRestored => _backupRestored;

  @override
  bool get restoringBackup => _restoringBackup;

  @override
  Future<void> restoreBackup() => _restoreBackup();

  @override
  Future<void> rememberPage(OnboardingPage page) async {
    _page = page;
    try {
      await _saveProgress();
    } catch (e, stack) {
      _log.e('Failed to save setup step', e, stack);
    }
  }

  @override
  Future<bool> save() async {
    try {
      await _storeSetup();
      return true;
    } catch (e) {
      _showSetupError(e);
      return false;
    }
  }

  /// The end of the first run. The flags change only here, because the app's
  /// routes start over with them.
  Future<bool> _finishOnboarding() async {
    try {
      await ref
          .read(settingsProvider.notifier)
          .setFirstLaunchComplete(skipTutorial: true);
      await _progressStore.clear();
      if (mounted) context.go('/');
      return true;
    } catch (e) {
      _showSetupError(e);
      return false;
    }
  }

  void _showSetupError(Object error) {
    if (!mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarError(context.friendlyError(error))),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialization = _initDeviceInfo();
    if (_platform == TargetPlatform.android) {
      _folderSelectionSubscription = PlatformBridge.setupFolderSelectionEvents()
          .listen((_) => unawaited(_refreshAfterResume()));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_folderSelectionSubscription?.cancel());
    _pageController?.dispose();
    _languageScrollController.dispose();
    super.dispose();
  }

  Future<void> _initDeviceInfo() async {
    try {
      await ref.read(settingsProvider.notifier).ensureLoaded();
      if (_platform == TargetPlatform.android) {
        _androidSdkVersion =
            await PlatformBridge.getAndroidSdkVersion() ??
            (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      }
      final saved = await _progressStore.readDraft();
      if (!mounted) return;
      _selectedLocale = ref.read(settingsProvider).locale;
      if (saved != null) {
        final draft = jsonDecode(saved) as Map<String, dynamic>;
        _currentStep = ((draft['step'] as int?) ?? 0).clamp(0, _totalSteps - 1);
        _page = OnboardingPage.values.asNameMap()[draft['page']];
        _selectedDirectory = draft['directory'] as String?;
        _selectedDirectoryBookmark = draft['bookmark'] as String?;
        _selectedTreeUri = draft['treeUri'] as String?;
        _moreDirectories = [...?(draft['more'] as List?)?.cast<String>()];
        _backupRestored = draft['backupRestored'] == true;
      }
      if (_isDesktop) {
        _desktopDefaultDirectory = await resolveDesktopDefaultOutputDirectory();
        _selectedDirectory ??= _desktopDefaultDirectory;
      } else if (isAndroidTv) {
        _selectedDirectory ??= await _getDefaultDirectory();
      }
      await _checkInitialPermissions();
      if (_platform == TargetPlatform.android) await _restoreSelectedFolder();
    } catch (e, stack) {
      _log.e('Failed to restore setup progress', e, stack);
    } finally {
      if (mounted) {
        _pageController = PageController(initialPage: _currentStep);
        setState(() => _initializing = false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshAfterResume());
    }
  }

  Future<void> _refreshAfterResume() async {
    await _initialization;
    if (!mounted) return;
    try {
      await _checkInitialPermissions();
      if (_platform == TargetPlatform.android) await _restoreSelectedFolder();
    } catch (e, stack) {
      _log.e('Failed to refresh setup permissions', e, stack);
    }
  }

  Future<void> _saveProgress({int? step}) async {
    await _progressStore.writeDraft({
      'step': step ?? _currentStep,
      'page': _page?.name,
      'directory': _selectedDirectory,
      'bookmark': _selectedDirectoryBookmark,
      'treeUri': _selectedTreeUri,
      'more': _moreDirectories,
      'backupRestored': _backupRestored,
    });
  }

  /// Restores a backup before the rest is set up. The folder and the
  /// permissions still come from the steps after this one.
  Future<void> _restoreBackup() async {
    if (_isLoading) return;
    final restored = await pickAndRestoreBackup(
      context,
      ref,
      firstSetup: true,
      onBusy: (busy) {
        if (mounted) setState(() => _isLoading = _restoringBackup = busy);
      },
    );
    if (!mounted) return;
    setState(() {
      // The backup's language applies from here on.
      _selectedLocale = ref.read(settingsProvider).locale;
      _backupRestored = _backupRestored || restored;
    });
    if (restored) await _saveProgress();
  }

  Future<void> _restoreSelectedFolder() => _folderRecovery ??=
      _readSelectedFolder().whenComplete(() => _folderRecovery = null);

  Future<void> _readSelectedFolder() async {
    final payload = await PlatformBridge.readSetupFolderSelection();
    if (payload == null || !mounted) return;
    final result = jsonDecode(payload) as Map<String, dynamic>;
    final uri = result['tree_uri'] as String? ?? '';
    if (uri.isNotEmpty) {
      final name = result['display_name'] as String? ?? '';
      setState(() {
        _selectedTreeUri = uri;
        _selectedDirectory = name.isEmpty ? uri : name;
      });
      await _saveProgress();
    }
    // Acknowledge only after the recovered selection is durable in Dart.
    await PlatformBridge.acknowledgeSetupFolderSelection(payload);
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _checkInitialPermissions() async {
    if (isAndroidTv) {
      if (mounted) {
        setState(() {
          _storagePermissionGranted = true;
          _notificationPermissionGranted = true;
        });
      }
      return;
    }
    if (_platform == TargetPlatform.iOS) {
      final notificationStatus = await Permission.notification.status;
      if (mounted) {
        setState(() {
          _storagePermissionGranted = true;
          _notificationPermissionGranted =
              notificationStatus.isGranted || notificationStatus.isProvisional;
        });
      }
    } else if (_platform == TargetPlatform.android) {
      final storageGranted = await _hasAndroidStoragePermission();

      PermissionStatus notificationStatus = PermissionStatus.granted;
      if (_androidSdkVersion >= 33) {
        notificationStatus = await Permission.notification.status;
      }
      final nearbyGranted = await LocalNetworkAccess.instance.isGranted();

      if (mounted) {
        setState(() {
          _storagePermissionGranted = storageGranted;
          _notificationPermissionGranted = notificationStatus.isGranted;
          _nearbyGranted = nearbyGranted;
        });
      }
    } else {
      setState(() {
        _storagePermissionGranted = true;
        _notificationPermissionGranted = true;
      });
    }
  }

  Future<bool> _hasAndroidStoragePermission() async {
    if (_androidSdkVersion >= 33 && await Permission.audio.isGranted) {
      return true;
    }
    if (_androidSdkVersion >= 30) {
      return Permission.manageExternalStorage.isGranted;
    }
    return Permission.storage.isGranted;
  }

  Future<void> _requestStoragePermission() async {
    if (_isLoading) return;
    final permissionAudio = context.l10n.permissionAudio;
    final permissionStorage = context.l10n.permissionStorage;
    setState(() => _isLoading = true);
    try {
      await _saveProgress();
      if (!mounted) return;
      if (_platform == TargetPlatform.iOS) {
        setState(() => _storagePermissionGranted = true);
      } else if (_platform == TargetPlatform.android) {
        var allGranted = await _hasAndroidStoragePermission();

        if (!allGranted && _androidSdkVersion >= 33) {
          var audioStatus = await Permission.audio.status;
          if (!audioStatus.isGranted) {
            audioStatus = await Permission.audio.request();
          }
          allGranted = audioStatus.isGranted;

          if (audioStatus.isPermanentlyDenied) {
            await _showPermissionDeniedDialog(permissionAudio);
            return;
          }
        } else if (!allGranted && _androidSdkVersion >= 30) {
          var manageStatus = await Permission.manageExternalStorage.status;
          if (!manageStatus.isGranted) {
            final shouldOpen = await _showAndroid11StorageDialog();
            if (shouldOpen) {
              await Permission.manageExternalStorage.request();
              await Future<void>.delayed(const Duration(milliseconds: 500));
              manageStatus = await Permission.manageExternalStorage.status;
            }
          }
          allGranted = manageStatus.isGranted;
        } else if (!allGranted) {
          final status = await Permission.storage.request();
          allGranted = status.isGranted;
          if (status.isPermanentlyDenied) {
            await _showPermissionDeniedDialog(permissionStorage);
            return;
          }
        }

        if (!mounted) return;
        setState(() => _storagePermissionGranted = allGranted);
        if (!allGranted && mounted) {
          showAppSnackBar(
            context,
            content: Text(context.l10n.setupPermissionDeniedMessage),
          );
        }
      } else {
        setState(() => _storagePermissionGranted = true);
      }
    } catch (e) {
      debugPrint('Permission error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<bool> _showAndroid11StorageDialog() => showAppConfirmDialog(
    context,
    title: context.l10n.setupStorageAccessRequired,
    message:
        '${context.l10n.setupStorageAccessMessageAndroid11}\n\n'
        '${context.l10n.setupAllowAccessToManageFiles}',
    confirmLabel: context.l10n.setupOpenSettings,
  );

  Future<void> _requestNotificationPermission() async {
    if (_isLoading) return;
    final permissionNotification = context.l10n.permissionNotification;
    setState(() => _isLoading = true);
    try {
      await _saveProgress();
      if (!mounted) return;
      if (_platform == TargetPlatform.iOS) {
        final status = await Permission.notification.request();
        if (!mounted) return;
        if (status.isGranted || status.isProvisional) {
          setState(() => _notificationPermissionGranted = true);
        } else if (status.isPermanentlyDenied) {
          await _showPermissionDeniedDialog(permissionNotification);
        }
      } else if (_androidSdkVersion >= 33) {
        final status = await Permission.notification.request();
        if (!mounted) return;
        if (status.isGranted) {
          setState(() => _notificationPermissionGranted = true);
        } else if (status.isPermanentlyDenied) {
          await _showPermissionDeniedDialog(permissionNotification);
        }
      } else {
        setState(() => _notificationPermissionGranted = true);
      }
    } catch (e, stack) {
      _log.e('Failed to request notification permission', e, stack);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _requestNearbyDevices() async {
    final permissionNearby = context.l10n.permissionNearbyDevices;
    setState(() => _isLoading = true);
    try {
      await _saveProgress();
      // Through Link, so discovery that found nothing without it starts over.
      await ref
          .read(linkClientControllerProvider.notifier)
          .requestLocalNetworkAccess();
      if (mounted) setState(() => _nearbyGranted = true);
    } on LocalNetworkPermissionException {
      if (mounted) await _showPermissionDeniedDialog(permissionNearby);
    } catch (e, stack) {
      _log.e('Failed to request nearby devices permission', e, stack);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _showPermissionDeniedDialog(String permissionType) async {
    await showAppDialog<void>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: Text(context.l10n.setupPermissionRequired(permissionType)),
        content: Text(
          context.l10n.setupPermissionRequiredMessage(permissionType),
        ),
        actions: [
          AppDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.dialogCancel),
          ),
          AppDialogAction(
            filled: true,
            onPressed: () {
              Navigator.pop(context);
              openAppSettings();
            },
            child: Text(context.l10n.setupOpenSettings),
          ),
        ],
      ),
    );
  }

  Future<void> _selectDirectory() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      // Persist before leaving Flutter: the OS may destroy this screen while
      // the external picker is visible, including on Android 13 devices.
      await _saveProgress();
      if (!mounted) return;
      if (_isDesktop) {
        await _pickDesktopDirectory();
      } else if (_platform == TargetPlatform.iOS) {
        await _showIOSDirectoryOptions();
      } else if (_platform == TargetPlatform.android) {
        Map<String, dynamic>? result;
        try {
          result = await PlatformBridge.pickSafTree(forSetup: true);
        } catch (e) {
          _log.w('Failed to open Android SAF picker: $e');
          if (mounted) showCannotOpenFileSnackBar(context, e);
        }
        if (!mounted) return;
        if (result != null) {
          final treeUri = result['tree_uri'] as String? ?? '';
          final displayName = result['display_name'] as String? ?? '';
          if (treeUri.isNotEmpty) {
            setState(() {
              _selectedTreeUri = treeUri;
              _selectedDirectory = displayName.isNotEmpty
                  ? displayName
                  : treeUri;
            });
            await _saveProgress();
          }
        }
        await _restoreSelectedFolder();
        if (!mounted) return;

        // Android fallback if user cancelled SAF picker
        if (_selectedTreeUri == null || _selectedTreeUri!.isEmpty) {
          final defaultDir = await _getDefaultDirectory();
          if (mounted) {
            final useDefault = await showAppConfirmDialog(
              context,
              title: context.l10n.setupUseDefaultFolder,
              message: '${context.l10n.setupNoFolderUseDefault}\n\n$defaultDir',
              confirmLabel: context.l10n.setupUseDefault,
            );
            if (useDefault) {
              if (!mounted) return;
              setState(() {
                _selectedTreeUri = '';
                _selectedDirectory = defaultDir;
              });
              await _saveProgress();
            }
          }
        }
      }
    } catch (e, stack) {
      _log.e('Failed to select setup folder', e, stack);
      if (mounted) showCannotOpenFileSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Desktop folders are plain paths: no SAF tree and no iOS bookmark.
  Future<void> _pickDesktopDirectory() async {
    final title = context.l10n.setupDownloadLocationTitle;
    final picked = await pickDesktopDirectoryPath(
      dialogTitle: title,
      initialDirectory: await resolveDesktopPickerInitialDirectory(
        _selectedDirectory,
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    _takeDesktopDirectory(picked);
    await _saveProgress();
  }

  void _takeDesktopDirectory(String path, {List<String> more = const []}) {
    setState(() {
      _selectedDirectory = path;
      _selectedDirectoryBookmark = null;
      _selectedTreeUri = null;
      _moreDirectories = more;
      _songsFound = 0;
    });
  }

  Future<void> _showIOSDirectoryOptions() async {
    final colorScheme = Theme.of(context).colorScheme;
    await showAppModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: Text(
                context.l10n.setupDownloadLocationTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Text(
                context.l10n.setupDownloadLocationIosMessage,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            AppSheetOptions(
              children: [
                ListTile(
                  leading: Icon(
                    Icons.folder_special,
                    color: colorScheme.primary,
                  ),
                  title: Text(context.l10n.setupAppDocumentsFolder),
                  onTap: () async {
                    final dir = await _getDefaultDirectory();
                    if (!mounted) return;
                    setState(() {
                      _selectedDirectory = dir;
                      _selectedDirectoryBookmark = null;
                    });
                    if (ctx.mounted) Navigator.pop(ctx);
                    await _saveProgress();
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.cloud,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  title: Text(context.l10n.setupChooseFromFiles),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Future<void>.delayed(
                      const Duration(milliseconds: 250),
                    );

                    IosPickedDirectory? picked;
                    try {
                      picked = await PlatformBridge.pickIosDirectory();
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              context.l10n.snackbarFolderPickerFailed(
                                context.friendlyError(e),
                              ),
                            ),
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                            duration: const Duration(seconds: 4),
                          ),
                        );
                      }
                      return;
                    }

                    if (picked == null) {
                      if (mounted) {
                        showAppSnackBar(
                          context,
                          content: Text(context.l10n.setupNoFolderPicked),
                        );
                      }
                      return;
                    }

                    final problem = validateIosPath(
                      picked.path,
                      bookmark: picked.bookmark,
                    );
                    if (problem != null) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(problem.message(context.l10n)),
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                            duration: const Duration(seconds: 4),
                          ),
                        );
                      }
                      return;
                    }

                    final pickedDir = picked;
                    if (!mounted) return;
                    setState(() {
                      _selectedDirectory = pickedDir.path;
                      _selectedDirectoryBookmark = pickedDir.bookmark;
                    });
                    await _saveProgress();
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Future<String> _getDefaultDirectory() async {
    if (isAndroidTv) {
      final appDir = await getApplicationDocumentsDirectory();
      return p.join(appDir.path, desktopOutputFolderName);
    }
    if (_platform == TargetPlatform.android) {
      final downloadDir = Directory('/storage/emulated/0/Download/Mornye');
      try {
        if (!await downloadDir.exists()) {
          await downloadDir.create(recursive: true);
        }
        return downloadDir.path;
      } catch (e) {
        debugPrint('Cannot create Download folder: $e');
      }
    }
    final appDir = await getApplicationDocumentsDirectory();
    return p.join(appDir.path, desktopOutputFolderName);
  }

  Future<void> _completeSetup() async {
    if (_selectedDirectory == null || _turning) return;
    setState(() => _isLoading = true);

    try {
      await _storeSetup();
      await ref
          .read(settingsProvider.notifier)
          .setFirstLaunchComplete(skipTutorial: _backupRestored);
      await _progressStore.clear();

      if (mounted) context.go(_backupRestored ? '/' : '/tutorial');
    } catch (e) {
      _showSetupError(e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Stores the folder and what comes with it.
  Future<void> _storeSetup() async {
    if (_platform != TargetPlatform.android ||
        _selectedTreeUri == null ||
        _selectedTreeUri!.isEmpty) {
      final iosBookmark = _platform == TargetPlatform.iOS
          ? _selectedDirectoryBookmark
          : null;
      if (iosBookmark == null || iosBookmark.isEmpty) {
        final dir = Directory(_selectedDirectory!);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
      }
      ref.read(settingsProvider.notifier).setStorageMode('app');
      ref
          .read(settingsProvider.notifier)
          .setDownloadDirectory(_selectedDirectory!, iosBookmark: iosBookmark);
      ref.read(settingsProvider.notifier).setDownloadTreeUri('');
    } else {
      ref.read(settingsProvider.notifier).setStorageMode('saf');
      ref
          .read(settingsProvider.notifier)
          .setDownloadTreeUri(
            _selectedTreeUri!,
            displayName: _selectedDirectory,
          );
    }

    // The folder was just chosen: the one-time prompt for older installs
    // must not ask a new one again on its first Home.
    if (_platform == TargetPlatform.android) {
      await const SafMigrationPromptStore().markShown();
    }
    await _addChosenFolderToLibrary();
  }

  /// Adds a folder the person chose, or one that turned out to hold songs, to
  /// the Library. The scan runs on after setup has closed.
  Future<void> _addChosenFolderToLibrary() async {
    if (!_folderIsOwnChoice && _songsFound == 0) return;
    final folder = _selectedDirectory!;
    final treeUri = _selectedTreeUri ?? '';
    try {
      final library = ref.read(localLibraryProvider.notifier);
      final sources = [
        await library.addSource(
          path: treeUri.isEmpty ? folder : treeUri,
          // A tree the picker did not name is named from its address.
          displayName: folder == treeUri ? '' : folder,
          bookmark: _selectedDirectoryBookmark,
        ),
        for (final more in _moreDirectories)
          await library.addSource(path: more, displayName: more),
      ];
      if (!mounted) return;
      ref.read(settingsProvider.notifier).setLocalLibraryEnabled(true);
      final backend = ref.read(extensionProvider.notifier);
      unawaited(_scanSources(backend, library, sources));
    } catch (e, stack) {
      // Setup still finishes; the folder can be added in Library settings.
      _log.e('Could not add the setup folder to the Library', e, stack);
    }
  }

  Future<void> _scanSources(
    ExtensionNotifier backend,
    LocalLibraryNotifier library,
    List<LocalLibrarySource> sources,
  ) async {
    // The native scan starts with the extensions, which wait for the system's
    // key store. That can take as long as someone needs to answer it.
    try {
      await backend.ensureInitialized();
    } catch (e) {
      _log.w('Scanning the setup folder without the extensions: $e');
    }
    for (final source in sources) {
      try {
        await library.startSourceScan(source.id, waitForCurrentScan: true);
      } catch (e, stack) {
        _log.e('The setup folder scan failed', e, stack);
      }
    }
  }

  void _nextPage() {
    if (_isStepCompleted(_currentStep)) {
      unawaited(_goToStep(_currentStep + 1));
    }
  }

  void _prevPage() {
    unawaited(_goToStep(_currentStep - 1));
  }

  Future<void> _goToStep(int step) async {
    if (_isLoading || _turning) return;
    _turning = true;
    try {
      await _saveProgress(step: step);
      if (!mounted) return;
      setState(() => _currentStep = step);
      // Match the tutorial's slow spatial spring and reduced motion.
      if (MediaQuery.disableAnimationsOf(context)) {
        _pageController?.jumpToPage(step);
      } else {
        final motion = AppMotion.spatialSlow(
          context,
          const AppMotionSpec(Duration(milliseconds: 300), Curves.easeInOut),
        );
        await _pageController?.animateToPage(
          step,
          duration: motion.duration,
          curve: motion.curve,
        );
      }
    } catch (e, stack) {
      _log.e('Failed to save setup step', e, stack);
    } finally {
      _turning = false;
    }
  }

  /// Only the last step, the folder, asks for something.
  bool _isStepCompleted(int step) =>
      step < _totalSteps - 1 || _selectedDirectory != null;

  @override
  Widget build(BuildContext context) {
    if (!isAndroidTv) {
      if (_initializing) {
        return const Scaffold(backgroundColor: OnboardingFlow.firstBackground);
      }
      return OnboardingFlow(
        setup: this,
        firstPage: _page,
        onDone: _finishOnboarding,
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    if (_initializing) {
      return const Scaffold(body: Center(child: AppLoadingIndicator()));
    }

    final isLastStep = _currentStep >= _totalSteps - 1;
    final expressive = materialExpressiveEnabled(context);
    final nextButton = !isLastStep
        ? FloatingActionButton.extended(
            onPressed: !_isLoading && _isStepCompleted(_currentStep)
                ? _nextPage
                : null,
            label: expressive
                ? Text(context.l10n.setupNext)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(context.l10n.setupNext),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward),
                    ],
                  ),
            icon: expressive ? const AppIcon(Icons.arrow_forward) : null,
          )
        : FloatingActionButton.extended(
            onPressed: _isLoading || _selectedDirectory == null
                ? null
                : _completeSetup,
            label: !expressive && _isLoading
                ? AppLoadingIndicator(size: 20, color: colorScheme.onPrimary)
                : Text(context.l10n.setupGetStarted),
            icon: !expressive
                ? const Icon(Icons.check)
                : _isLoading
                ? AppLoadingIndicator(size: 24, color: colorScheme.onPrimary)
                : const AppIcon(Icons.check),
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
          );

    // System back goes to the previous step, as the on-screen arrow does;
    // the first step still leaves normally.
    return PopScope(
      canPop: _currentStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _prevPage();
      },
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        body: SafeArea(
          child: Column(
            children: [
              _buildStepHeader(colorScheme),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _buildWelcomeStep(colorScheme),
                    _buildLanguageStep(colorScheme),
                    _buildDirectoryStep(colorScheme),
                  ],
                ),
              ),
            ],
          ),
        ),
        floatingActionButton: nextButton,
      ),
    );
  }
}
