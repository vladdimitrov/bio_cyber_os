import '../models/ingredient.dart';

typedef PortionMacros = ({double p, double c, double f, double cal});

/// Nutrition of [portionGrams] of a recipe made from [parts].
///
/// Nothing is rounded here: rounding calories per gram turns a light dish into
/// 0 kcal and a rich one into twice its value.
PortionMacros recipePortionMacros(
  Iterable<({double grams, Ingredient? food})> parts,
  double portionGrams,
) {
  double weight = 0, p = 0, c = 0, f = 0, cal = 0;
  for (final part in parts) {
    final food = part.food;
    if (food == null || part.grams <= 0) continue;
    weight += part.grams;
    final factor = part.grams / 100.0;
    p += food.proteinPer100g * factor;
    c += food.carbsPer100g * factor;
    f += food.fatPer100g * factor;
    cal += food.caloriesPer100g * factor;
  }
  if (weight <= 0 || portionGrams <= 0) return (p: 0, c: 0, f: 0, cal: 0);
  final share = portionGrams / weight;
  return (p: p * share, c: c * share, f: f * share, cal: cal * share);
}
