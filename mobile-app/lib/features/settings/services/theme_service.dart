import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persists and broadcasts the user's selected [ThemeMode] (System Default,
/// Light, or Dark) using `shared_preferences`.
class ThemeService extends ChangeNotifier {
  ThemeService([this._preferences]);

  static const String _themeModeStorageKey = 'dmeas_theme_mode';

  SharedPreferences? _preferences;
  ThemeMode _themeMode = ThemeMode.system;
  bool _initialized = false;

  ThemeMode get themeMode => _themeMode;
  bool get isInitialized => _initialized;

  /// Loads the persisted theme preference, defaulting to [ThemeMode.system].
  Future<void> initialize() async {
    if (_initialized) {
      return;
    }
    try {
      _preferences ??= await SharedPreferences.getInstance();
      final String? stored = _preferences?.getString(_themeModeStorageKey);
      _themeMode = _decodeThemeMode(stored);
    } catch (_) {
      _themeMode = ThemeMode.system;
    } finally {
      _initialized = true;
      notifyListeners();
    }
  }

  /// Updates the active theme mode and persists it locally.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode && _initialized) {
      return;
    }
    _themeMode = mode;
    notifyListeners();
    try {
      _preferences ??= await SharedPreferences.getInstance();
      await _preferences?.setString(
        _themeModeStorageKey,
        _encodeThemeMode(mode),
      );
    } catch (_) {
      // Non-fatal: keep in-memory selection even if storage is unavailable.
    }
  }

  static String _encodeThemeMode(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
  }

  static ThemeMode _decodeThemeMode(String? value) {
    return switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }
}

/// Inherited notifier providing [ThemeService] throughout the widget tree.
class ThemeScope extends InheritedNotifier<ThemeService> {
  const ThemeScope({
    super.key,
    required ThemeService themeService,
    required super.child,
  }) : super(notifier: themeService);

  static ThemeService of(BuildContext context) {
    final ThemeScope? scope = context
        .dependOnInheritedWidgetOfExactType<ThemeScope>();
    assert(scope != null, 'ThemeScope not found in widget tree.');
    return scope!.notifier!;
  }
}
