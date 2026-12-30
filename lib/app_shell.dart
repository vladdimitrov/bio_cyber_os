import 'package:flutter/material.dart';

import 'package:bio_cyber_os/l10n/app_localizations.dart';

import 'features/analytics/screens/analytics_screen.dart';
import 'features/command/screens/command_screen.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/cyber_theme_settings.dart';
import 'core/util/app_day.dart';
import 'core/widgets/cyber_panel.dart';
import 'features/config/screens/settings_screen.dart';
import 'features/fuel/screens/fuel_dashboard_screen.dart';
import 'features/intake/screens/daily_intake_screen.dart';
import 'features/library/screens/library_screen.dart';
import 'features/vitals/screens/check_in_screen.dart';

class AppShell extends StatefulWidget {
  static final GlobalKey<_AppShellState> _shellKey =
      GlobalKey<_AppShellState>();

  const AppShell({super.key});

  static Key get shellKey => _shellKey;

  static void openFuel({String? focusLogId, DateTime? focusDate}) {
    _shellKey.currentState?._openFuel(
      focusLogId: focusLogId,
      focusDate: focusDate,
    );
  }

  static void openSupps({String? focusLogId, DateTime? focusDate}) {
    _shellKey.currentState?._openSupps(
      focusLogId: focusLogId,
      focusDate: focusDate,
    );
  }

  static void openMeds({String? focusLogId, DateTime? focusDate}) {
    _shellKey.currentState?._openMeds(
      focusLogId: focusLogId,
      focusDate: focusDate,
    );
  }

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  int _intakeTabIndex = 0;
  String? _fuelFocusLogId;
  DateTime? _fuelFocusDate;
  String? _suppsFocusLogId;
  DateTime? _suppsFocusDate;
  String? _medsFocusLogId;
  DateTime? _medsFocusDate;

  void _openFuel({String? focusLogId, DateTime? focusDate}) {
    setState(() {
      _index = 1;
      _fuelFocusLogId = focusLogId;
      _fuelFocusDate = focusDate;
    });
  }

  void _openSupps({String? focusLogId, DateTime? focusDate}) {
    setState(() {
      _index = 2;
      _intakeTabIndex = 0;
      _suppsFocusLogId = focusLogId;
      _suppsFocusDate = focusDate;
    });
  }

  void _openMeds({String? focusLogId, DateTime? focusDate}) {
    setState(() {
      _index = 2;
      _intakeTabIndex = 1;
      _medsFocusLogId = focusLogId;
      _medsFocusDate = focusDate;
    });
  }

  void _navigate(int i) {
    AppDay.check();
    setState(() {
      _index = i;
      if (i != 1) {
        _fuelFocusLogId = null;
        _fuelFocusDate = null;
      }
      if (i != 2) {
        _suppsFocusLogId = null;
        _suppsFocusDate = null;
        _medsFocusLogId = null;
        _medsFocusDate = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = Localizations.localeOf(context).languageCode == 'bg';
    String tr(String en, String bul) => bg ? bul : en;
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          CommandScreen(
            isActive: _index == 0,
            onFuel: () => _navigate(1),
            onIntake: () => _navigate(2),
            onVitals: () => _navigate(3),
            onReports: () => _navigate(5),
          ),
          FuelDashboardScreen(
            focusLogId: _fuelFocusLogId,
            focusDate: _fuelFocusDate,
            isActive: _index == 1,
          ),
          DailyIntakeScreen(
            initialTabIndex: _intakeTabIndex,
            focusSuppLogId: _suppsFocusLogId,
            focusSuppDate: _suppsFocusDate,
            focusMedLogId: _medsFocusLogId,
            focusMedDate: _medsFocusDate,
          ),
          const CheckInScreen(),
          _MoreScreen(onNavigate: _navigate),
          AnalyticsScreen(isActive: _index == 5),
          const LibraryScreen(),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index < 4 ? _index : 4,
        onDestinationSelected: _navigate,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.dashboard_outlined),
            selectedIcon: const Icon(Icons.dashboard),
            label: tr('Today', 'Днес'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.restaurant_outlined),
            selectedIcon: const Icon(Icons.restaurant),
            label: tr('Fuel', 'Храна'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.medication_outlined),
            selectedIcon: const Icon(Icons.medication),
            label: tr('Intake', 'Прием'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.favorite_border),
            selectedIcon: const Icon(Icons.favorite),
            label: tr('Vitals', 'Витални'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.more_horiz),
            label: tr('More', 'Още'),
          ),
        ],
      ),
    );
  }
}

class _MoreScreen extends StatelessWidget {
  const _MoreScreen({required this.onNavigate});
  final ValueChanged<int> onNavigate;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final bg = Localizations.localeOf(context).languageCode == 'bg';
    String tr(String en, String bul) => bg ? bul : en;
    return Scaffold(
      appBar: AppBar(title: Text(tr('CONTROL DECK', 'КОНТРОЛЕН ПАНЕЛ'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          CyberPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.insights_outlined),
                  title: Text(loc.navReports),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => onNavigate(5),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.library_books_outlined),
                  title: Text(loc.navLibrary),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => onNavigate(6),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.settings_outlined),
                  title: Text(loc.navConfig),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => onNavigate(7),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            tr('Appearance', 'Външен вид'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 10),
          ValueListenableBuilder<CyberPalette>(
            valueListenable: CyberThemeSettings.palette,
            builder: (context, selected, _) => CyberPanel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final palette in CyberPalette.values)
                    ListTile(
                      onTap: () => CyberThemeSettings.select(palette),
                      leading: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: palette.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      title: Text(
                        palette.label,
                        style: const TextStyle(color: AppColors.text),
                      ),
                      trailing: Icon(
                        selected == palette
                            ? Icons.check_circle
                            : Icons.circle_outlined,
                        color: selected == palette
                            ? palette.accent
                            : AppColors.muted,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
