import 'package:shared_preferences/shared_preferences.dart';

/// Service untuk mengelola status tutorial dan hints untuk first-time users
class TutorialService {
  TutorialService._private();
  static final TutorialService instance = TutorialService._private();

  // Keys untuk tracking tutorial completion
  static const String _keyHomeScreenTutorial = 'tutorial_home_screen_completed';
  static const String _keyTransactionTutorial =
      'tutorial_transaction_completed';
  static const String _keyCategoriesTutorial = 'tutorial_categories_completed';
  static const String _keyAccountsTutorial = 'tutorial_accounts_completed';
  static const String _keyGoalsTutorial = 'tutorial_goals_completed';
  static const String _keyGroupTutorial = 'tutorial_group_completed';
  static const String _keyGoldTutorial = 'tutorial_gold_completed';
  static const String _keySyncTutorial = 'tutorial_sync_completed';
  static const String _keyFirstLaunch = 'app_first_launch';
  static const String _keyInteractiveAppTour =
      'tutorial_interactive_app_tour_completed';
  static const String _keyInteractiveTourRequested =
      'tutorial_interactive_app_tour_requested';

  /// The per-screen spotlight tours (Add Transaction, Categories, Accounts,
  /// Goals, Gold, Sync) used to start by themselves on a first visit. They are
  /// Indonesian-only and have no Skip button, which is the opposite of a calm
  /// first run, so they stay off; every screen keeps its bilingual "?" hint.
  /// The four-step Home tour is separate and unaffected.
  static const bool screenToursEnabled = false;

  /// Check if this is the first time the app is launched
  Future<bool> isFirstLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyFirstLaunch) ?? true;
  }

  /// Mark first launch as completed
  Future<void> markFirstLaunchCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyFirstLaunch, false);
  }

  /// Check if home screen tutorial has been completed
  Future<bool> hasCompletedHomeScreenTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyHomeScreenTutorial) ?? false;
  }

  /// Mark home screen tutorial as completed
  Future<void> markHomeScreenTutorialCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyHomeScreenTutorial, true);
  }

  /// Check if transaction tutorial has been completed
  Future<bool> hasCompletedTransactionTutorial() async {
    if (!screenToursEnabled) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyTransactionTutorial) ?? false;
  }

  /// Mark transaction tutorial as completed
  Future<void> markTransactionTutorialCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyTransactionTutorial, true);
  }

  /// Check if categories tutorial has been completed
  Future<bool> hasCompletedCategoriesTutorial() async {
    if (!screenToursEnabled) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyCategoriesTutorial) ?? false;
  }

  /// Mark categories tutorial as completed
  Future<void> markCategoriesTutorialCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCategoriesTutorial, true);
  }

  /// Check if accounts tutorial has been completed
  Future<bool> hasCompletedAccountsTutorial() async {
    if (!screenToursEnabled) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAccountsTutorial) ?? false;
  }

  /// Mark accounts tutorial as completed
  Future<void> markAccountsTutorialCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAccountsTutorial, true);
  }

  /// Check if goals tutorial has been completed
  Future<bool> hasCompletedGoalsTutorial() async {
    if (!screenToursEnabled) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyGoalsTutorial) ?? false;
  }

  /// Mark goals tutorial as completed
  Future<void> markGoalsTutorialCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyGoalsTutorial, true);
  }

  /// Check if group tutorial has been completed
  Future<bool> hasCompletedGroupTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyGroupTutorial) ?? false;
  }

  /// Mark group tutorial as completed
  Future<void> markGroupTutorialCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyGroupTutorial, true);
  }

  /// Check if gold tutorial has been completed
  Future<bool> hasCompletedGoldTutorial() async {
    if (!screenToursEnabled) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyGoldTutorial) ?? false;
  }

  /// Mark gold tutorial as completed
  Future<void> markGoldTutorialCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyGoldTutorial, true);
  }

  /// Check if sync tutorial has been completed
  Future<bool> hasCompletedSyncTutorial() async {
    if (!screenToursEnabled) return true;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keySyncTutorial) ?? false;
  }

  /// Mark sync tutorial as completed
  Future<void> markSyncTutorialCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keySyncTutorial, true);
  }

  /// Reset all tutorials (for testing or user request)
  Future<void> resetAllTutorials() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyHomeScreenTutorial, false);
    await prefs.setBool(_keyTransactionTutorial, false);
    await prefs.setBool(_keyCategoriesTutorial, false);
    await prefs.setBool(_keyAccountsTutorial, false);
    await prefs.setBool(_keyGoalsTutorial, false);
    await prefs.setBool(_keyGroupTutorial, false);
    await prefs.setBool(_keyGoldTutorial, false);
    await prefs.setBool(_keySyncTutorial, false);
    await prefs.setBool(_keyInteractiveAppTour, false);
    await prefs.setBool(_keyInteractiveTourRequested, false);
  }

  Future<bool> hasCompletedInteractiveAppTour() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyInteractiveAppTour) ?? false;
  }

  Future<void> markInteractiveAppTourCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyInteractiveAppTour, true);
  }

  Future<void> requestInteractiveAppTour() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyInteractiveTourRequested, true);
  }

  Future<bool> consumeInteractiveAppTourRequest() async {
    final prefs = await SharedPreferences.getInstance();
    final requested = prefs.getBool(_keyInteractiveTourRequested) ?? false;
    if (requested) {
      await prefs.setBool(_keyInteractiveTourRequested, false);
    }
    return requested;
  }
}
