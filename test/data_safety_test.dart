import 'package:bio_cyber_os/core/models/ingredient.dart';
import 'package:bio_cyber_os/core/reports/analytics_models.dart';
import 'package:bio_cyber_os/core/reports/pdf_export_service.dart';
import 'package:bio_cyber_os/core/services/global_barcode_lookup_service.dart';
import 'package:bio_cyber_os/core/services/recipe_ingredients_store.dart';
import 'package:bio_cyber_os/core/services/recipe_macros.dart';
import 'package:bio_cyber_os/core/util/app_day.dart';
import 'package:bio_cyber_os/core/widgets/undo_delete.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Ingredient _food(double kcal) => Ingredient.fromJson({
  'id': '1',
  'name': 'x',
  'calories_per_100g': kcal,
  'protein_per_100g': 10,
});

class _Store implements RecipeIngredientsStore {
  _Store(this.rows, {this.unique = false, this.dropOnDelete = false});

  List<RecipeIngredientRow> rows;
  final bool unique;
  final bool dropOnDelete;
  bool offline = false;
  static int _id = 100;

  @override
  Future<List<RecipeIngredientRow>> read() async => [...rows];

  @override
  Future<void> insert(List<RecipeIngredientRow> next) async {
    if (offline) throw Exception('offline');
    final ids = {for (final r in rows) r['ingredient_id']};
    if (unique && next.any((r) => !ids.add(r['ingredient_id']))) {
      throw const PostgrestException(message: 'duplicate', code: '23505');
    }
    rows = [
      ...rows,
      for (final r in next) {...r, 'id': _id++},
    ];
  }

  @override
  Future<void> upsert(List<RecipeIngredientRow> next) async {
    for (final r in next) {
      rows = [
        ...rows.where((x) => x['ingredient_id'] != r['ingredient_id']),
        r,
      ];
    }
  }

  @override
  Future<void> deleteWhereIn(String column, List<Object> values) async {
    if (dropOnDelete) throw Exception('offline');
    rows = rows.where((r) => !values.contains(r[column])).toList();
  }

  Map<Object?, Object?> get grams => {
    for (final r in rows) r['ingredient_id']: r['amount_grams'],
  };
}

void main() {
  test('recipe calories are not rounded per gram', () {
    for (final (kcal, want) in [(40, 120), (140, 420), (160, 480), (260, 780)]) {
      final m = recipePortionMacros([
        (grams: 200.0, food: _food(kcal.toDouble())),
        (grams: 300.0, food: _food(kcal.toDouble())),
      ], 300);
      expect(m.cal, closeTo(want, 0.001));
      expect(m.p, closeTo(30, 0.001));
    }
    expect(recipePortionMacros([], 300).cal, 0);
  });

  group('saving a recipe', () {
    final old = [
      {'id': 1, 'ingredient_id': 'a', 'amount_grams': 10},
      {'id': 2, 'ingredient_id': 'b', 'amount_grams': 20},
    ];
    final next = [
      {'ingredient_id': 'b', 'amount_grams': 25},
      {'ingredient_id': 'c', 'amount_grams': 30},
    ];

    for (final unique in [false, true]) {
      test('replaces the ingredients (unique: $unique)', () async {
        final s = _Store(old, unique: unique);
        await replaceRecipeIngredients(s, next);
        expect(s.rows, hasLength(2));
        expect(s.grams, {'b': 25, 'c': 30});
      });
    }

    test('a dropped connection never loses the old ones', () async {
      final s = _Store(old)..offline = true;
      await expectLater(replaceRecipeIngredients(s, next), throwsException);
      expect(s.rows, old);
    });

    test('saving again cleans up after a half-finished save', () async {
      final half = _Store(old, dropOnDelete: true);
      await expectLater(replaceRecipeIngredients(half, next), throwsException);
      expect(half.rows, hasLength(4));
      final again = _Store(half.rows);
      await replaceRecipeIngredients(again, next);
      expect(again.rows, hasLength(2));
      expect(again.grams, {'b': 25, 'c': 30});
    });
  });

  test('a supplement label counts only with the same barcode', () {
    bool same(dynamic a, String b) =>
        GlobalBarcodeLookupService.isSameBarcode(a, b);
    expect(same('7 68585 00612 0', '768585006120'), isTrue);
    expect(same('7 68585 00612 0', '0768585006120'), isTrue);
    expect(same('8 50069 00717 1', '768585006120'), isFalse);
    expect(same(null, '768585006120'), isFalse);
    expect(same('', ''), isFalse);
  });

  test('a new day moves only screens that showed the old one', () {
    final today = AppDay.today.value;
    final tomorrow = DateTime(today.year, today.month, today.day + 1);
    AppDay.check(tomorrow.add(const Duration(hours: 8)));
    expect(AppDay.today.value, tomorrow);
    expect(AppDay.rollover(today), tomorrow);
    expect(AppDay.rollover(DateTime(2020)), isNull);
  });

  testWidgets('the PDF embeds a font with Bulgarian letters', (tester) async {
    await tester.runAsync(() async {
      final bytes = await PdfExportService.buildDailyPlanPdf(
        date: DateTime(2026, 5, 1),
        lines: const [
          DailyPlanLine(
            block: 'MORNING',
            timeLabel: '08:00',
            name: 'Аналгин и щъркелово мляко — ≈',
            amountUnit: '1 таблетка',
            categoryLabel: 'MED',
          ),
        ],
      );
      final text = String.fromCharCodes(bytes);
      expect(text, contains('Roboto'));
      expect(text, isNot(contains('Helvetica')));
    });
  });

  group('delete with undo', () {
    late int deleted, restored;
    Future<void> start(WidgetTester tester) async {
      deleted = restored = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => deleteWithUndo(
                  messenger: ScaffoldMessenger.of(context),
                  message: 'gone',
                  undoLabel: 'UNDO',
                  restore: () => restored++,
                  delete: () async => deleted++,
                ),
                child: const Text('delete'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('delete'));
      await tester.pumpAndSettle();
    }

    testWidgets('finishes on its own', (tester) async {
      await start(tester);
      expect(deleted, 0);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('gone'), findsNothing);
      expect((deleted, restored), (1, 0));
    });

    testWidgets('UNDO keeps the item', (tester) async {
      await start(tester);
      await tester.tap(find.text('UNDO'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect((deleted, restored), (0, 1));
    });

    testWidgets('leaving the app finishes it once', (tester) async {
      await start(tester);
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      expect(deleted, 1);
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect((deleted, restored), (1, 0));
    });

    testWidgets('a second delete does not wait for the first', (tester) async {
      await start(tester);
      await tester.tap(find.text('delete'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(deleted, 1);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(deleted, 2);
    });
  });
}
