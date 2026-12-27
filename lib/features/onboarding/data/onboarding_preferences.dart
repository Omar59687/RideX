import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kOnboardingCompletedKey = 'ridex_onboarding_completed_v1';

abstract interface class OnboardingPreferences {
  Future<bool> isCompleted();
  Future<void> markCompleted();
}

final class SharedPreferencesOnboardingPreferences
    implements OnboardingPreferences {
  const SharedPreferencesOnboardingPreferences();

  @override
  Future<bool> isCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(kOnboardingCompletedKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> markCompleted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kOnboardingCompletedKey, true);
    } catch (_) {
      // Persistence failure never blocks entry into Welcome.
    }
  }
}

final class InMemoryOnboardingPreferences implements OnboardingPreferences {
  InMemoryOnboardingPreferences({bool initialCompleted = false})
      : _completed = initialCompleted;

  bool _completed;

  @override
  Future<bool> isCompleted() async => _completed;

  @override
  Future<void> markCompleted() async {
    _completed = true;
  }
}

final onboardingPreferencesProvider = Provider<OnboardingPreferences>(
  (_) => const SharedPreferencesOnboardingPreferences(),
);
