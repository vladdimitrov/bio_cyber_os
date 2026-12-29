import 'package:bio_cyber_os/core/theme/app_colors.dart';
import 'package:bio_cyber_os/core/theme/app_theme.dart';
import 'package:bio_cyber_os/core/theme/cyber_theme_settings.dart';
import 'package:bio_cyber_os/core/widgets/cyber_panel.dart';
import 'package:bio_cyber_os/core/widgets/cyber_progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Every palette keeps readable neutral text and its own accent', () {
    for (final palette in CyberPalette.values) {
      final theme = AppTheme.forPalette(palette);
      expect(theme.colorScheme.primary, palette.accent);
      expect(theme.colorScheme.onSurface, AppColors.text);
      expect(theme.scaffoldBackgroundColor, AppColors.background);
    }
  });

  test('Palette selection persists and invalid values fall back', () async {
    SharedPreferences.setMockInitialValues({});
    await CyberThemeSettings.select(CyberPalette.neural);
    CyberThemeSettings.palette.value = CyberPalette.cyan;
    await CyberThemeSettings.load();
    expect(CyberThemeSettings.palette.value, CyberPalette.neural);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cyber_theme_palette', 'unknown');
    await CyberThemeSettings.load();
    expect(CyberThemeSettings.palette.value, CyberPalette.cyan);
  });

  testWidgets('Progress remains usable for zero goals and over-target intake', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forPalette(CyberPalette.cyan),
        home: const Scaffold(
          body: Column(
            children: [
              CyberProgress(
                label: 'No target',
                valueLabel: '0 / 0',
                consumed: 0,
                planned: 0,
                target: 0,
                color: AppColors.cyan,
              ),
              CyberProgress(
                label: 'Above goal',
                valueLabel: '120 / 100',
                consumed: 120,
                planned: 150,
                target: 100,
                pendingLabel: 'Planned +30',
                color: AppColors.violet,
              ),
              CyberMetric(
                label: 'Heart rate',
                value: '—',
                color: AppColors.red,
                icon: Icons.favorite_border,
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('120 / 100'), findsOneWidget);
    expect(find.text('Planned +30'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
  });
}
