import 'package:bio_cyber_os/features/food/screens/meal_photo_screen.dart';
import 'package:bio_cyber_os/features/food/services/meal_photo_service.dart';
import 'package:bio_cyber_os/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('recognized foods are parsed and unusable entries dropped', () {
    final res = MealAnalysis.fromJson({
      'items': [
        {
          'name': 'Печена сьомга',
          'grams': 140,
          'grams_min': 110,
          'grams_max': 170,
          'kcal_per_100g': 206,
          'protein_per_100g': 22.1,
          'carbs_per_100g': 0,
          'fat_per_100g': 12.4,
        },
        {'name': '', 'grams': 50},
        {'name': 'Краставица', 'grams': 0},
      ],
      'scale_reference': 'hand',
    });
    expect(res.scaleReference, 'hand');
    expect(res.items.single.name, 'Печена сьомга');
    expect(res.items.single.protein, 22.1);
    expect(res.items.single.withGrams(200).grams, 200);
  });

  test('nutrition values are checked before they can be saved', () {
    NutritionCheck of(num? kcal, num? p, num? c, num? f) => MealItem.fromJson({
      'name': 'x',
      'grams': 100,
      'kcal_per_100g': kcal,
      'protein_per_100g': p,
      'carbs_per_100g': c,
      'fat_per_100g': f,
    })!.check;
    expect(of(206, 22, 0, 12), NutritionCheck.ok); // salmon
    expect(of(884, 0, 0, 100), NutritionCheck.ok); // oil
    expect(of(15, 0.7, 3.6, 0.1), NutritionCheck.ok); // cucumber
    expect(of(0, 0, 0, 0), NutritionCheck.ok); // water
    expect(of(231, 0, 0, 0), NutritionCheck.doubtful); // spirits
    expect(of(60, 22, 0, 12), NutritionCheck.doubtful);
    expect(of(5000, 22, 0, 12), NutritionCheck.impossible);
    expect(of(400, 60, 60, 0), NutritionCheck.impossible);
    expect(of(206, null, 0, 12), NutritionCheck.impossible);
    expect(of(206, 22, -1, 12), NutritionCheck.impossible);
  });

  test('the weight range always contains the estimate', () {
    final item = MealItem.fromJson({
      'name': 'x',
      'grams': 100,
      'grams_min': 150,
      'grams_max': 50,
    })!;
    expect((item.gramsMin, item.gramsMax), (100, 100));
  });

  test('impossible hand sizes are ignored', () {
    final hand = HandSize.fromJson({
      'middle_finger_length_cm': 8.2,
      'index_finger_length_cm': 80,
      'index_finger_width_cm': null,
    });
    expect(hand.values, {'middle_finger_length_cm': 8.2});
  });

  test('server replies map to messages the user can act on', () {
    MealPhotoError of(int s, [String? code]) => MealPhotoException.fromResponse(
      s,
      code == null ? 'text' : {'error': code},
    ).error;
    expect(of(404), MealPhotoError.notConfigured);
    expect(of(503, 'not_configured'), MealPhotoError.notConfigured);
    expect(of(429, 'daily_limit'), MealPhotoError.dailyLimit);
    expect(of(429, 'total_limit'), MealPhotoError.totalLimit);
    expect(of(401), MealPhotoError.signIn);
    expect(of(502, 'no_result'), MealPhotoError.failed);
  });

  for (final locale in const [Locale('bg'), Locale('en')]) {
    testWidgets('impossible foods cannot be saved (${locale.languageCode})', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic> food(String name, num kcal, num p, num f) => {
        'name': name,
        'grams': 100,
        'kcal_per_100g': kcal,
        'protein_per_100g': p,
        'carbs_per_100g': 0,
        'fat_per_100g': f,
      };
      MealPhotoResult? saved;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                saved = await Navigator.of(context).push<MealPhotoResult>(
                  MaterialPageRoute(
                    builder: (_) => MealPhotoScreen(
                      canLogAsEaten: true,
                      initialResult: MealAnalysis.fromJson({
                        'items': [
                          food('Salmon', 206, 22, 12),
                          food('Broken', 5000, 22, 12),
                          food('Rum', 231, 0, 0),
                        ],
                        'scale_reference': 'hand',
                      }),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final l = AppLocalizations.of(
        tester.element(find.byType(MealPhotoScreen)),
      )!;
      expect(find.text(l.mealPhotoImpossible), findsOneWidget);
      expect(find.text(l.mealPhotoDoubtful), findsOneWidget);
      expect(find.text(l.aiEstimateNote), findsOneWidget);
      expect(find.text(l.mealPhotoTotal('437')), findsOneWidget);

      await tester.tap(find.byType(Checkbox).at(1), warnIfMissed: false);
      await tester.enterText(find.byType(TextField).last, '6000');
      await tester.pump();
      expect(find.text(l.mealPhotoTooHeavy), findsOneWidget);
      await tester.tap(find.text(l.mealPhotoLogEaten));
      await tester.pumpAndSettle();
      expect(saved!.items.map((i) => i.name), ['Salmon']);
    });

    testWidgets('hand scale screen fits a small phone (${locale.languageCode})', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HandCalibrationScreen(
            initial: HandSize.fromJson({'middle_finger_length_cm': 8.2}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('8.2'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField).first, '80');
      final save = find.byIcon(Icons.check);
      await tester.scrollUntilVisible(save, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(save);
      await tester.pump();
      expect(find.byType(HandCalibrationScreen), findsOneWidget);
    });
  }
}
