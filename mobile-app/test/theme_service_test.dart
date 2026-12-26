import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dmeas_mobile/features/settings/services/theme_service.dart';

void main() {
  group('ThemeService', () {
    test('defaults to ThemeMode.system when no preference is saved', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ThemeService service = ThemeService();
      await service.initialize();

      expect(service.isInitialized, isTrue);
      expect(service.themeMode, ThemeMode.system);
    });

    test(
      'persists and reloads Light, Dark, and System theme preferences',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final ThemeService first = ThemeService();
        await first.initialize();

        await first.setThemeMode(ThemeMode.dark);
        expect(first.themeMode, ThemeMode.dark);

        final ThemeService reloadedDark = ThemeService();
        await reloadedDark.initialize();
        expect(reloadedDark.themeMode, ThemeMode.dark);

        await reloadedDark.setThemeMode(ThemeMode.light);
        final ThemeService reloadedLight = ThemeService();
        await reloadedLight.initialize();
        expect(reloadedLight.themeMode, ThemeMode.light);

        await reloadedLight.setThemeMode(ThemeMode.system);
        final ThemeService reloadedSystem = ThemeService();
        await reloadedSystem.initialize();
        expect(reloadedSystem.themeMode, ThemeMode.system);
      },
    );
  });
}
