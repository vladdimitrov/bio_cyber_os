import 'package:supabase_flutter/supabase_flutter.dart';

typedef RecipeIngredientRow = Map<String, dynamic>;

/// The database steps [replaceRecipeIngredients] needs; faked in tests.
abstract class RecipeIngredientsStore {
  Future<List<RecipeIngredientRow>> read();

  /// One request, so either all rows are saved or none.
  Future<void> insert(List<RecipeIngredientRow> rows);
  Future<void> upsert(List<RecipeIngredientRow> rows);
  Future<void> deleteWhereIn(String column, List<Object> values);
}

class SupabaseRecipeIngredients implements RecipeIngredientsStore {
  SupabaseRecipeIngredients(this._client, this._recipeId);

  static const _table = 'recipe_ingredients';
  final SupabaseClient _client;
  final Object _recipeId;

  List<RecipeIngredientRow> _owned(List<RecipeIngredientRow> rows) => [
    for (final r in rows) {...r, 'recipe_id': _recipeId},
  ];

  @override
  Future<List<RecipeIngredientRow>> read() =>
      _client.from(_table).select().eq('recipe_id', _recipeId);

  @override
  Future<void> insert(List<RecipeIngredientRow> rows) =>
      _client.from(_table).insert(_owned(rows));

  @override
  Future<void> upsert(List<RecipeIngredientRow> rows) => _client
      .from(_table)
      .upsert(_owned(rows), onConflict: 'recipe_id,ingredient_id');

  @override
  Future<void> deleteWhereIn(String column, List<Object> values) => _client
      .from(_table)
      .delete()
      .eq('recipe_id', _recipeId)
      .inFilter(column, values);
}

/// Replaces a recipe's ingredients without a moment in which they are gone:
/// the new rows are saved first and the old ones removed after that. If the
/// connection drops in between, both remain and saving again cleans up.
Future<void> replaceRecipeIngredients(
  RecipeIngredientsStore store,
  List<RecipeIngredientRow> next,
) async {
  final old = await store.read();
  var upserted = false;
  try {
    await store.insert(next);
  } on PostgrestException catch (e) {
    if (e.code != '23505') rethrow;
    // The table allows each ingredient once per recipe: update in place.
    final grams = <Object, double>{};
    for (final r in next) {
      final id = r['ingredient_id'] as Object;
      grams[id] = (grams[id] ?? 0) + (r['amount_grams'] as num).toDouble();
    }
    await store.upsert([
      for (final g in grams.entries)
        {'ingredient_id': g.key, 'amount_grams': g.value},
    ]);
    upserted = true;
  }

  final hasIds = old.every((r) => r['id'] != null);
  final column = upserted || !hasIds ? 'ingredient_id' : 'id';
  final keep = column == 'id'
      ? const <Object?>{}
      : {for (final r in next) r['ingredient_id']};
  final remove = {
    for (final r in old)
      if (r[column] != null && !keep.contains(r[column])) r[column] as Object,
  };
  if (remove.isNotEmpty) await store.deleteWhereIn(column, remove.toList());
}
