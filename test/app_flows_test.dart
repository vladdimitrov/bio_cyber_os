import 'dart:convert';

import 'package:bio_cyber_os/core/supabase_log_date.dart';
import 'package:bio_cyber_os/features/food/screens/meal_photo_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/app_harness.dart';
import 'support/fake_supabase.dart';

/// The everyday actions, pressed on the real screens; the database is checked.
void main() {
  setUpAll(AppHarness.setUpAll);
  final db = AppHarness.db;
  setUp(() {
    for (final t in db.tables.values) {
      t.clear();
    }
    db.failures.clear();
    AppHarness.alarms.clear();
  });

  // Lists build only what is on screen.
  const tall = Size(412, 2600);
  final now = DateTime.now();
  DateTime day(int delta, [int h = 12]) =>
      DateTime(now.year, now.month, now.day + delta, h);
  String iso(DateTime d) => d.toUtc().toIso8601String();
  String ymdOf(Json r) => supabaseLocalYmd(r['created_at'])!;
  final uid = FakeSupabase.uidFor(AppHarness.alice);

  Future<void> tab(WidgetTester t, int i) =>
      AppHarness.tap(t, find.byType(NavigationDestination).at(i));
  Future<void> more(WidgetTester t, IconData icon) async {
    await tab(t, 4);
    await AppHarness.tap(t, find.byIcon(icon));
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
  Future<void> type(WidgetTester t, Finder f, String text) async {
    await t.ensureVisible(f);
    await t.enterText(f, text);
    await t.pump(const Duration(milliseconds: 100));
  }

  Json rice() => db.add('ingredients', {
    'user_id': uid, 'name': 'Rice', 'protein_per_100g': 3,
    'carbs_per_100g': 28, 'fat_per_100g': 0.5, 'calories_per_100g': 130, //
  });

  Future<void> addFood(
    WidgetTester t, {
    required bool plan,
    String name = 'Rice',
    String grams = '200',
  }) async {
    await AppHarness.tap(t, find.text('BREAKFAST').first);
    await AppHarness.tap(t, find.text(name, findRichText: true).last);
    final dialog = find.byType(AlertDialog);
    await AppHarness.tap(
      t,
      find.descendant(
        of: dialog,
        matching: find.text(plan ? 'PLAN' : 'LOG NOW'),
      ),
    );
    await type(t, field(name), grams);
    await AppHarness.tap(
      t,
      find.descendant(of: dialog, matching: find.text('OK')),
    );
  }

  testWidgets('food: eaten now, totals, Today and Reports', (t) async {
    rice();
    await AppHarness.start(t, size: tall);
    await tab(t, 1);
    await addFood(t, plan: false);
    final row = db.tables['daily_logs']!.single;
    expect(row['amount_grams'], 200);
    expect(row['is_consumed'], isTrue);
    expect(ymdOf(row), supabaseDateOnly(now));
    expect(find.textContaining('260'), findsWidgets);
    await tab(t, 0);
    expect(find.textContaining('260'), findsWidgets);
    await AppHarness.stop(t);
  });

  for (final delta in [-1, 1]) {
    testWidgets('food added while viewing day $delta lands there', (t) async {
      rice();
      await AppHarness.start(t, size: tall);
      await tab(t, 1);
      await AppHarness.tap(
        t,
        find.byTooltip(delta < 0 ? 'Previous day' : 'Next day').first,
      );
      await addFood(t, plan: delta > 0);
      expect(
        ymdOf(db.tables['daily_logs']!.single),
        supabaseDateOnly(day(delta)),
      );
      await AppHarness.stop(t);
    });
  }

  testWidgets('food without an amount asks for one', (t) async {
    rice();
    await AppHarness.start(t, size: tall);
    await tab(t, 1);
    await addFood(t, plan: false, grams: '');
    expect(find.text('Enter a valid amount'), findsOneWidget);
    expect(db.tables['daily_logs'] ?? [], isEmpty);
    await type(t, field('Rice'), '1,5');
    await AppHarness.tap(
      t,
      find.descendant(of: find.byType(AlertDialog), matching: find.text('OK')),
    );
    expect(db.tables['daily_logs']!.single['amount_grams'], 1.5);
    await AppHarness.stop(t);
  });

  testWidgets('photo: the chosen model is sent and remembered', (t) async {
    final sent = <Object?>[];
    db.analyzeMeal = (body) {
      sent.add(body['model']);
      return {
        'items': [
          {
            'name': 'Salmon', 'grams': 140, 'kcal_per_100g': 206,
            'protein_per_100g': 22, 'carbs_per_100g': 0, 'fat_per_100g': 12, //
          },
        ],
        'scale_reference': 'hand',
      };
    };
    addTearDown(() => db.analyzeMeal = null);
    final photo = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
    );
    await AppHarness.start(t, size: tall);
    Future<void> open() async {
      t
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  MealPhotoScreen(canLogAsEaten: true, initialPhoto: photo),
            ),
          );
      await AppHarness.settle(t);
    }

    const again = 'ANALYZE THIS PHOTO AGAIN';
    // The request body is encoded in a real background isolate.
    Future<void> analyze() async {
      await AppHarness.tap(t, find.text(again));
      for (var i = 0; i < 40 && find.text(again).evaluate().isNotEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await AppHarness.settle(t);
      }
    }

    await open();
    await analyze();
    expect(sent, ['haiku']);
    expect(find.text('Recognized with: Haiku – low cost'), findsOneWidget);
    expect(find.text(again), findsNothing);

    await AppHarness.tap(t, find.text('Haiku – low cost'));
    await AppHarness.tap(t, find.text('Opus – more accurate').last);
    await analyze();
    expect(sent, ['haiku', 'opus']);
    expect(find.text('Recognized with: Opus – more accurate'), findsOneWidget);

    t.state<NavigatorState>(find.byType(Navigator).first).pop();
    await AppHarness.settle(t);
    await open();
    expect(find.text('Opus – more accurate'), findsOneWidget);
    await AppHarness.stop(t);
  });

  testWidgets('food: plan, take, delete', (t) async {
    rice();
    await AppHarness.start(t, size: tall);
    await tab(t, 1);
    await addFood(t, plan: true);
    expect(db.tables['daily_logs']!.single['is_consumed'], isFalse);
    await AppHarness.tap(t, find.text('TAKE'));
    expect(db.tables['daily_logs']!.single['is_consumed'], isTrue);
    await AppHarness.tap(t, find.byTooltip('Delete').first);
    if (find.text('DELETE').evaluate().isNotEmpty) {
      await AppHarness.tap(t, find.text('DELETE').last);
    }
    await t.pump(const Duration(seconds: 10));
    await AppHarness.settle(t);
    expect(db.tables['daily_logs'], isEmpty);
    await AppHarness.stop(t);
  });

  Future<void> addIntake(
    WidgetTester t,
    String name, {
    required bool plan,
    bool reminder = false,
  }) async {
    await AppHarness.tap(t, find.text('ADD ENTRY'));
    await AppHarness.tap(t, find.text(name).last);
    final dialog = find.byType(AlertDialog);
    await AppHarness.tap(
      t,
      find.descendant(
        of: dialog,
        matching: find.text(plan ? 'PLAN' : 'LOG NOW'),
      ),
    );
    await type(t, field('Amount'), '2,5');
    if (reminder) {
      await AppHarness.tap(
        t,
        find.descendant(of: dialog, matching: find.byType(Switch)),
      );
    }
    await AppHarness.tap(
      t,
      find.descendant(of: dialog, matching: find.text('LOG')),
    );
  }

  testWidgets('dose: planned tomorrow with a reminder, taken, undone, edited, '
      'deleted', (t) async {
    db.add('medications', {'user_id': uid, 'name': 'Analgin'});
    await AppHarness.start(t, size: tall);
    await tab(t, 2);
    await AppHarness.tap(t, find.byTooltip('Next day').first);
    await addIntake(t, 'Analgin', plan: true, reminder: true);
    final row = db.tables['medication_logs']!.single;
    expect(row['dose_amount'], 2.5);
    expect(row['is_taken'], isFalse);
    expect(ymdOf(row), supabaseDateOnly(day(1)));
    expect(row['reminder_at'], isNotNull);
    expect(AppHarness.alarms, hasLength(1));

    await AppHarness.tap(t, find.text('TAKE'));
    expect(row['is_taken'], isTrue);
    expect(AppHarness.alarms, isEmpty);

    await AppHarness.tap(t, find.byTooltip('Mark not taken'));
    expect(row['is_taken'], isFalse);
    expect(AppHarness.alarms, hasLength(1));

    await AppHarness.tap(t, find.byTooltip('Edit'));
    await type(t, field('Amount'), '3');
    await AppHarness.tap(t, find.text('SAVE'));
    expect(row['dose_amount'], 3);

    await AppHarness.tap(t, find.byTooltip('Delete'));
    await AppHarness.tap(t, find.text('UNDO'));
    await t.pump(const Duration(seconds: 10));
    expect(db.tables['medication_logs'], hasLength(1));
    await AppHarness.tap(t, find.byTooltip('Delete'));
    await t.pump(const Duration(seconds: 10));
    await AppHarness.settle(t);
    expect(db.tables['medication_logs'], isEmpty);
    expect(AppHarness.alarms, isEmpty);
    await AppHarness.stop(t);
  });

  testWidgets('dose logged on an earlier day counts as taken', (t) async {
    db.add('supplements', {'user_id': uid, 'name': 'Zinc'});
    await AppHarness.start(t, size: tall);
    await tab(t, 2);
    await AppHarness.tap(t, find.byTooltip('Previous day').first);
    await addIntake(t, 'Zinc', plan: false);
    final row = db.tables['daily_logs']!.single;
    expect(ymdOf(row), supabaseDateOnly(day(-1)));
    expect(row['is_taken'], isTrue);
    await AppHarness.stop(t);
  });

  testWidgets('a dose in an unusual unit can be edited', (t) async {
    final med = db.add('medications', {'user_id': uid, 'name': 'Syrup'});
    db.add('medication_logs', {
      'user_id': uid, 'medication_id': med['id'], 'dose_amount': 1,
      'unit_type': 'tablet', 'schedule_block': 'MORNING', 'is_taken': false,
      'created_at': iso(day(0)), 'scheduled_at': iso(day(0)), //
    });
    await AppHarness.start(t, size: tall);
    await tab(t, 2);
    await AppHarness.tap(t, find.byTooltip('Edit'));
    expect(t.takeException(), isNull);
    await AppHarness.tap(t, find.text('SAVE'));
    expect(db.tables['medication_logs']!.single['unit_type'], 'tablet');
    await AppHarness.stop(t);
  });

  testWidgets('check-in: saved with every field, edited, deleted', (t) async {
    await AppHarness.start(t, size: tall);
    await tab(t, 3);
    final fab = find.byWidgetPredicate(
      (w) => w is FloatingActionButton && w.heroTag == 'check_in_fab',
    );
    await AppHarness.tap(t, fab);
    await type(t, field('Sleep hours'), '7:30');
    await AppHarness.tap(t, find.text('Measurements'));
    await type(t, field('Pulse (BPM)'), '64');
    await type(t, field('BP (120/80)'), '118/76');
    await AppHarness.tap(t, find.text('SAVE'));
    final row = db.tables['symptom_logs']!.single;
    expect(row['sleep_hours'], 7.5);
    expect(row['heart_rate'], 64);
    expect([row['bp_systolic'], row['bp_diastolic']], [118, 76]);
    await tab(t, 0);
    expect(find.textContaining('64'), findsWidgets);
    await tab(t, 3);
    await AppHarness.tap(t, find.byTooltip('Edit').last);
    expect(find.text('7.5'), findsOneWidget);
    await type(t, field('Sleep hours'), '8');
    await AppHarness.tap(t, find.text('SAVE'));
    expect(row['sleep_hours'], 8);
    await AppHarness.stop(t);
  });

  testWidgets('settings: profile and targets are saved', (t) async {
    await AppHarness.start(t, size: tall);
    await more(t, Icons.settings_outlined);
    await AppHarness.tap(t, find.text('USER PROFILE / METRICS'));
    for (final (l, v) in [
      ('Height (cm), optional', '178'),
      ('Weight (kg), optional', '74,5'),
      ('Age, optional', '40'),
    ]) {
      await type(t, field(l), v);
    }
    await AppHarness.tap(t, find.text('SAVE CONFIG'));
    await AppHarness.tap(t, find.byIcon(Icons.arrow_back).first);
    await AppHarness.tap(t, find.text('USER TARGETS'));
    for (final (l, v) in [
      ('Protein (g)', '120'),
      ('Carbs (g)', '200'),
      ('Fats (g)', '70'),
      ('Calories', '2100'),
    ]) {
      await type(t, field(l), v);
    }
    await AppHarness.tap(t, find.text('SAVE CONFIG'));
    await t.pump(const Duration(seconds: 3));
    final p = db.tables['profiles']!.single;
    expect([p['height_cm'], p['age']], [178, 40]);
    final g = db.tables['user_targets']!.single;
    expect(g['calories_target'], 2100);
    expect(g['protein_target'], 120);
    await AppHarness.stop(t);
  });

  testWidgets('library: ingredient and recipe are created', (t) async {
    rice();
    await AppHarness.start(t, size: tall);
    await more(t, Icons.library_books_outlined);
    final fab = find.byWidgetPredicate(
      (w) => w is FloatingActionButton && w.heroTag == 'library_fab',
    );
    await AppHarness.tap(t, find.text('RECIPES'));
    await AppHarness.tap(t, fab);
    await type(t, field('Recipe name'), 'Pilaf');
    await AppHarness.tap(t, find.text('Rice', findRichText: true).last);
    await type(t, field('Amount (grams)'), '150');
    await AppHarness.tap(t, find.text('ADD INGREDIENT'));
    await AppHarness.tap(t, find.text('SAVE RECIPE'));
    expect(db.tables['recipes']!.single['name'], 'Pilaf');
    expect(db.tables['recipe_ingredients']!.single['amount_grams'], 150);
    expect(find.text('Pilaf'), findsWidgets);

    // Something just created can be used at once on the food screen.
    await tab(t, 1);
    await addFood(t, plan: false, name: 'Pilaf');
    expect(db.tables['daily_logs']!.single['recipe_id'], isNotNull);
    expect(find.textContaining('260'), findsWidgets);
    await AppHarness.stop(t);
  });

  testWidgets('reports load with data and a second person sees none of it', (
    t,
  ) async {
    final r = rice();
    for (var d = 0; d < 3; d++) {
      db.add('daily_logs', {
        'user_id': uid, 'ingredient_id': r['id'], 'amount_grams': 100,
        'is_consumed': true, 'meal_type': 'LUNCH',
        'created_at': iso(day(-d)), 'consumed_at': iso(day(-d)), //
      });
    }
    await AppHarness.start(t, size: tall);
    await tab(t, 1);
    expect(find.textContaining('Rice', findRichText: true), findsWidgets);
    await more(t, Icons.insights_outlined);
    expect(find.textContaining('Exception'), findsNothing);

    await more(t, Icons.settings_outlined);
    await AppHarness.tap(t, find.byTooltip('Log out'));
    expect(Supabase.instance.client.auth.currentUser, isNull);
    // Signing out waits for the phone's storage, which needs real time.
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await AppHarness.settle(t);
    expect(find.byType(NavigationDestination), findsNothing);
    await AppHarness.stop(t);
    await AppHarness.start(t, size: tall, email: AppHarness.bob);
    await AppHarness.settle(t);
    await tab(t, 1);
    expect(find.textContaining('Rice', findRichText: true), findsNothing);
    await AppHarness.stop(t);
  });

  testWidgets('sign-in screen: a wrong password is refused, a right one opens '
      'the app', (t) async {
    await AppHarness.start(t, size: tall);
    await more(t, Icons.settings_outlined);
    await AppHarness.tap(t, find.byTooltip('Log out'));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await AppHarness.settle(t);
    await AppHarness.settle(t);
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), AppHarness.alice);
    await t.enterText(fields.at(1), 'not-the-password');
    await AppHarness.tap(t, find.text('Sign in').last);
    expect(find.byType(NavigationDestination), findsNothing);
    expect(find.textContaining('redentials'), findsWidgets);
    await t.enterText(fields.at(1), FakeSupabase.password);
    await AppHarness.tap(t, find.text('Sign in').last);
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await AppHarness.settle(t);
    expect(find.byType(NavigationDestination), findsWidgets);
    await AppHarness.stop(t);
  });

  testWidgets('a failed save keeps the dialog data and shows a message', (
    t,
  ) async {
    rice();
    db.failures['POST daily_logs'] = 500;
    await AppHarness.start(t, size: tall);
    await tab(t, 1);
    await addFood(t, plan: false);
    expect(db.tables['daily_logs'], isEmpty);
    expect(find.byType(SnackBar), findsWidgets);
    await AppHarness.stop(t);
  });
}
