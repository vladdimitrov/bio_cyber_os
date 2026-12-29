import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum CyberPalette {
  cyan('Cyber Cyan', Color(0xFF00E5E8)),
  matrix('Matrix Green', Color(0xFF39FF88)),
  neural('Neural Purple', Color(0xFFB491FF)),
  crimson('Crimson Protocol', Color(0xFFFF5277));

  const CyberPalette(this.label, this.accent);
  final String label;
  final Color accent;
}

abstract final class CyberThemeSettings {
  static const _key = 'cyber_theme_palette';
  static final palette = ValueNotifier(CyberPalette.cyan);

  static Future<void> load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      palette.value = CyberPalette.values.firstWhere(
        (p) => p.name == saved,
        orElse: () => CyberPalette.cyan,
      );
    } catch (_) {
      palette.value = CyberPalette.cyan;
    }
  }

  static Future<void> select(CyberPalette value) async {
    palette.value = value;
    try {
      await (await SharedPreferences.getInstance()).setString(_key, value.name);
    } catch (_) {
      // The selected palette still works for the current session.
    }
  }
}
