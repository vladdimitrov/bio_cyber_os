import 'package:flutter/material.dart';

/// Brand gold (`#FFD700`) — use for login, Fuel, Meds, and other gold accents.
abstract final class AppColors {
  AppColors._();

  static const Color background = Color(0xFF070B12);
  static const Color surface = Color(0xFF111A24);
  static const Color text = Color(0xFFE6EDF3);
  static const Color muted = Color(0xFF8A9BAD);
  static const Color outline = Color(0xFF314453);
  static const Color cyan = Color(0xFF00E5E8);
  static const Color green = Color(0xFF35E88B);
  static const Color violet = Color(0xFFA78BFA);
  static const Color amber = Color(0xFFFFCA58);
  static const Color red = Color(0xFFFF5277);

  static const Color cyberGold = Color(0xFFFFD700);

  /// Muted gold for secondary text on dark backgrounds (alpha 0x88).
  static const Color cyberGoldMuted = Color(0x88FFD700);
}
