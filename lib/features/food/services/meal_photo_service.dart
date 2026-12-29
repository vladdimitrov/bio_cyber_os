import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

double? _num(dynamic v) {
  final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return d != null && d.isFinite && d >= 0 ? d : null;
}

/// Hand measurements in centimetres, used as the scale in meal photos.
class HandSize {
  static const keys = <String>[
    'middle_finger_length_cm',
    'index_finger_length_cm',
    'index_finger_width_cm',
    'thumb_nail_width_cm',
    'knuckles_width_cm',
  ];

  /// Same limits as the server function, which rejects anything outside them.
  static const limits = <String, (double, double)>{
    'middle_finger_length_cm': (3, 15),
    'index_finger_length_cm': (3, 15),
    'index_finger_width_cm': (0.5, 4),
    'thumb_nail_width_cm': (0.4, 4),
    'knuckles_width_cm': (4, 15),
  };

  final Map<String, double> values;

  const HandSize._(this.values);

  factory HandSize.fromJson(Map<String, dynamic> json) {
    final out = <String, double>{};
    for (final k in keys) {
      final v = _num(json[k]);
      if (v != null && isValid(k, v)) out[k] = v;
    }
    return HandSize._(out);
  }

  static bool isValid(String key, double v) =>
      v >= limits[key]!.$1 && v <= limits[key]!.$2;

  bool get isEmpty => values.isEmpty;
}

/// One recognised food. Macros are per 100 g, as in the ingredient library.
class MealItem {
  final String name;
  final double grams;
  final double gramsMin;
  final double gramsMax;
  final double kcal;
  final double protein;
  final double carbs;
  final double fat;

  const MealItem({
    required this.name,
    required this.grams,
    required this.gramsMin,
    required this.gramsMax,
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
  });

  /// Null when the entry has no name or weight to log.
  static MealItem? fromJson(Map<String, dynamic> m) {
    final name = '${m['name'] ?? ''}'.trim();
    final grams = _num(m['grams']) ?? 0;
    if (name.isEmpty || grams <= 0) return null;
    return MealItem(
      name: name,
      grams: grams,
      gramsMin: _num(m['grams_min']) ?? grams,
      gramsMax: _num(m['grams_max']) ?? grams,
      kcal: _num(m['kcal_per_100g']) ?? 0,
      protein: _num(m['protein_per_100g']) ?? 0,
      carbs: _num(m['carbs_per_100g']) ?? 0,
      fat: _num(m['fat_per_100g']) ?? 0,
    );
  }

  MealItem withGrams(double g) => MealItem(
    name: name,
    grams: g,
    gramsMin: gramsMin,
    gramsMax: gramsMax,
    kcal: kcal,
    protein: protein,
    carbs: carbs,
    fat: fat,
  );
}

class MealAnalysis {
  final List<MealItem> items;

  /// `ruler`, `hand`, `tableware` or `none`.
  final String scaleReference;

  const MealAnalysis(this.items, this.scaleReference);

  factory MealAnalysis.fromJson(Map<String, dynamic> json) {
    final raw = json['items'];
    return MealAnalysis([
      if (raw is List)
        for (final e in raw)
          if (e is Map) ?MealItem.fromJson(Map<String, dynamic>.from(e)),
    ], '${json['scale_reference'] ?? 'none'}');
  }
}

enum MealPhotoError { notConfigured, dailyLimit, signIn, noRuler, busy, failed }

class MealPhotoException implements Exception {
  final MealPhotoError error;
  const MealPhotoException(this.error);

  /// Maps the server function's reply to something the user can act on.
  factory MealPhotoException.fromResponse(int status, dynamic details) {
    final code = details is Map ? '${details['error'] ?? ''}' : '';
    return MealPhotoException(switch (code) {
      'not_configured' => MealPhotoError.notConfigured,
      'daily_limit' => MealPhotoError.dailyLimit,
      'not_signed_in' => MealPhotoError.signIn,
      'busy' => MealPhotoError.busy,
      // 404 without our own code: the function has not been deployed.
      _ => switch (status) {
        404 => MealPhotoError.notConfigured,
        401 => MealPhotoError.signIn,
        _ => MealPhotoError.failed,
      },
    });
  }
}

class MealPhotoService {
  MealPhotoService._();

  static String? _handKey() {
    final uid = Supabase.instance.client.auth.currentUser?.id;
    return uid == null ? null : 'hand_size_$uid';
  }

  /// Only the measurements are kept, on this phone; the photo never is.
  static Future<HandSize?> loadHand() async {
    final key = _handKey();
    if (key == null) return null;
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null) return null;
    try {
      final hand = HandSize.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      return hand.isEmpty ? null : hand;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveHand(HandSize hand) async {
    final key = _handKey();
    if (key == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (hand.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, jsonEncode(hand.values));
    }
  }

  static Future<Map<String, dynamic>> _invoke(Map<String, dynamic> body) async {
    try {
      final res = await Supabase.instance.client.functions
          .invoke('analyze-meal', body: body)
          .timeout(const Duration(seconds: 120));
      return Map<String, dynamic>.from(res.data as Map);
    } on FunctionException catch (e) {
      throw MealPhotoException.fromResponse(e.status, e.details);
    } on TimeoutException {
      throw const MealPhotoException(MealPhotoError.busy);
    } catch (_) {
      throw const MealPhotoException(MealPhotoError.failed);
    }
  }

  static Future<HandSize> measureHand(Uint8List photo) async {
    final json = await _invoke({'mode': 'hand', 'image': base64Encode(photo)});
    final raw = json['hand'];
    final hand = HandSize.fromJson(
      raw is Map ? Map<String, dynamic>.from(raw) : const {},
    );
    if (json['ruler_readable'] != true || hand.isEmpty) {
      throw const MealPhotoException(MealPhotoError.noRuler);
    }
    return hand;
  }

  static Future<MealAnalysis> analyzeMeal(
    Uint8List photo, {
    required String locale,
    HandSize? hand,
  }) async {
    final json = await _invoke({
      'mode': 'meal',
      'image': base64Encode(photo),
      'locale': locale == 'bg' ? 'bg' : 'en',
      if (hand != null && !hand.isEmpty) 'hand': hand.values,
    });
    return MealAnalysis.fromJson(json);
  }
}
