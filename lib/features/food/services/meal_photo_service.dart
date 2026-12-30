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

/// Whether an estimate can be true at all.
enum NutritionCheck {
  ok,

  /// The calories do not follow from the macros. Normal for alcohol, otherwise
  /// a reason to look twice.
  doubtful,

  /// A value is missing or physically impossible; must not be saved.
  impossible,
}

/// Values are per 100 g; null means the value is missing or negative.
NutritionCheck checkNutrition({
  required double? kcal,
  required double? protein,
  required double? carbs,
  required double? fat,
}) {
  if (kcal == null || protein == null || carbs == null || fat == null) {
    return NutritionCheck.impossible;
  }
  // Pure fat, the most energy-dense food, has 900 kcal. The small margins are
  // for rounding.
  if (kcal > 905 || protein + carbs + fat > 102) {
    return NutritionCheck.impossible;
  }
  final expected = 4 * protein + 4 * carbs + 9 * fat;
  final larger = kcal > expected ? kcal : expected;
  final tolerance = larger * 0.25 > 30 ? larger * 0.25 : 30;
  return (kcal - expected).abs() > tolerance
      ? NutritionCheck.doubtful
      : NutritionCheck.ok;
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
  final NutritionCheck check;

  /// More than this in one portion is a typo or a misread photo.
  static const maxGrams = 5000.0;

  const MealItem({
    required this.name,
    required this.grams,
    required this.gramsMin,
    required this.gramsMax,
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    this.check = NutritionCheck.ok,
  });

  /// Null when the entry has no name or weight to log.
  static MealItem? fromJson(Map<String, dynamic> m) {
    final name = '${m['name'] ?? ''}'.trim();
    final grams = _num(m['grams']) ?? 0;
    if (name.isEmpty || grams <= 0) return null;
    final min = _num(m['grams_min']) ?? grams;
    final max = _num(m['grams_max']) ?? grams;
    final kcal = _num(m['kcal_per_100g']);
    final protein = _num(m['protein_per_100g']);
    final carbs = _num(m['carbs_per_100g']);
    final fat = _num(m['fat_per_100g']);
    return MealItem(
      name: name,
      grams: grams,
      // The range always contains the estimate.
      gramsMin: min < grams ? min : grams,
      gramsMax: max > grams ? max : grams,
      kcal: kcal ?? 0,
      protein: protein ?? 0,
      carbs: carbs ?? 0,
      fat: fat ?? 0,
      check: checkNutrition(
        kcal: kcal,
        protein: protein,
        carbs: carbs,
        fat: fat,
      ),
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
    check: check,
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

enum MealPhotoError {
  notConfigured,
  dailyLimit,
  totalLimit,
  signIn,
  noRuler,
  busy,
  failed,
}

class MealPhotoException implements Exception {
  final MealPhotoError error;
  const MealPhotoException(this.error);

  /// Maps the server function's reply to something the user can act on.
  factory MealPhotoException.fromResponse(int status, dynamic details) {
    final code = details is Map ? '${details['error'] ?? ''}' : '';
    return MealPhotoException(switch (code) {
      'not_configured' => MealPhotoError.notConfigured,
      'daily_limit' => MealPhotoError.dailyLimit,
      'total_limit' => MealPhotoError.totalLimit,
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

/// The names the server function accepts.
enum MealPhotoModel { opus, haiku }

class MealPhotoService {
  MealPhotoService._();

  static const _modelKey = 'meal_photo_model';

  /// Opus unless the user chose otherwise: in a real trial Haiku took coffee
  /// for soy sauce.
  static Future<MealPhotoModel> loadModel() async {
    final name = (await SharedPreferences.getInstance()).getString(_modelKey);
    return MealPhotoModel.values.asNameMap()[name] ?? MealPhotoModel.opus;
  }

  static Future<void> saveModel(MealPhotoModel model) async {
    await (await SharedPreferences.getInstance()).setString(
      _modelKey,
      model.name,
    );
  }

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
    required MealPhotoModel model,
    HandSize? hand,
  }) async {
    final json = await _invoke({
      'mode': 'meal',
      'image': base64Encode(photo),
      'locale': locale == 'bg' ? 'bg' : 'en',
      'model': model.name,
      if (hand != null && !hand.isEmpty) 'hand': hand.values,
    });
    return MealAnalysis.fromJson(json);
  }
}
