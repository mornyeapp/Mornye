import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// Answers what the first run asks for and keeps what it was told.
class FakeOnboardingSetup implements OnboardingSetup {
  FakeOnboardingSetup({
    this.tickets = SetupTicket.values,
    this.refusesStorage = false,
    this.backupRestored = false,
    this.failsToSave = false,
    this.songs = 0,
  });

  final bool refusesStorage;
  final bool failsToSave;

  /// How many songs any folder holds.
  final int songs;
  final allowed = <SetupTicket>{};
  final remembered = <OnboardingPage>[];
  final taken = <String>[];
  String? savedFolder;
  int saves = 0;
  int folderRequests = 0;

  @override
  final List<SetupTicket> tickets;
  @override
  bool backupRestored;
  @override
  bool get restoringBackup => false;
  @override
  String? folder;
  @override
  bool folderIsOwnChoice = false;
  @override
  String locale = 'en';

  @override
  bool isAllowed(SetupTicket ticket) => allowed.contains(ticket);
  @override
  Future<void> allow(SetupTicket ticket) async {
    if (!refusesStorage) allowed.add(ticket);
  }

  @override
  Future<void> chooseFolder() async {
    folderRequests++;
    folder = 'Music';
    folderIsOwnChoice = true;
  }

  @override
  Future<void> useDefaultFolder() async => folder = '/music/Mornye';
  @override
  Future<void> takeFolders(List<String> paths) async {
    taken.addAll(paths);
    folder = paths.first;
    folderIsOwnChoice = true;
  }

  @override
  Stream<int> countSongs() => Stream.value(songs);
  @override
  void chooseLocale(String code) => locale = code;
  @override
  Future<void> restoreBackup() async => backupRestored = true;
  @override
  Future<void> rememberPage(OnboardingPage page) async => remembered.add(page);
  @override
  Future<bool> save() async {
    saves++;
    savedFolder = folder;
    return !failsToSave;
  }
}
